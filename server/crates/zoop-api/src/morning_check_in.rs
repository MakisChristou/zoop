//! Private check-ins for the current local day. Historical answers remain readable.
use crate::{AppState, auth::Principal, error::ApiError, query::validate_tz};
use axum::{
    Extension, Json,
    extract::{Path, State},
};
use chrono::NaiveDate;
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Feeling {
    Fine,
    Off,
}
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Input {
    feeling: Feeling,
    timezone: String,
}
#[derive(Debug, Serialize)]
pub(crate) struct Entry {
    feeling: Option<String>,
}

pub(crate) async fn get(
    State(state): State<AppState>,
    Extension(principal): Extension<Principal>,
    Path((device, day)): Path<(String, NaiveDate)>,
) -> Result<Json<Entry>, ApiError> {
    if matches!(principal, Principal::Legacy) {
        return Err(ApiError::Forbidden);
    }
    Ok(Json(Entry {
        feeling: state.store.morning_check_in(&device, day).await?,
    }))
}

pub(crate) async fn put(
    State(state): State<AppState>,
    Extension(principal): Extension<Principal>,
    Path((device, day)): Path<(String, NaiveDate)>,
    Json(input): Json<Input>,
) -> Result<Json<Entry>, ApiError> {
    if !matches!(principal, Principal::Device(_)) {
        return Err(ApiError::Forbidden);
    }
    validate_tz(&input.timezone)?;
    let today = state.store.local_today(&input.timezone).await?;
    if day != today {
        return Err(ApiError::BadRequest("Check in for today.".into()));
    }
    let value = match input.feeling {
        Feeling::Fine => "fine",
        Feeling::Off => "off",
    };
    state
        .store
        .save_morning_check_in(&device, day, value, &input.timezone)
        .await?;
    Ok(Json(Entry {
        feeling: Some(value.to_owned()),
    }))
}
