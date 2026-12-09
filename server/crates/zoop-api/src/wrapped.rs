//! Personalized recap of completed local days. Nothing is published or stored by viewing it.
use crate::{AppState, error::ApiError, query::validate_tz};
use axum::{
    Json,
    extract::{Path, Query, State},
};
use chrono::{Datelike, NaiveDate};
use serde::{Deserialize, Serialize};
use zoop_storage::WrappedDay;

#[derive(Debug, Deserialize)]
pub(crate) struct Options {
    tz: Option<String>,
}

#[derive(Debug, Serialize)]
pub(crate) struct Wrapped {
    year: i32,
    current_year: i32,
    /// Last completed local day included, even when some dates lacked recordings.
    through: Option<NaiveDate>,
    recorded_days: usize,
    /// One slot per elapsed calendar day, starting January 1.
    calendar: Vec<bool>,
    step_record: Option<StepRecord>,
    sleep: Option<Sleep>,
    training: Option<Training>,
}

#[derive(Debug, Serialize)]
struct StepRecord {
    date: NaiveDate,
    steps: i64,
    days: usize,
    series: Vec<Option<i64>>,
}
#[derive(Debug, Serialize)]
struct Sleep {
    mean_seconds: i64,
    nights: usize,
}
#[derive(Debug, Serialize)]
struct Training {
    workouts: i64,
    days: usize,
    monthly: Vec<i64>,
}

fn recap(year: i32, current_year: i32, through: Option<NaiveDate>, rows: &[WrappedDay]) -> Wrapped {
    let steps: Vec<_> = rows
        .iter()
        .filter_map(|row| row.steps.map(|count| (row.day, count)))
        .collect();
    // In a tie, feature the first day the person reached that count.
    let step_record = steps
        .iter()
        .rev()
        .max_by_key(|(_, count)| count)
        .filter(|(_, count)| *count > 0 && steps.len() >= 2)
        .map(|&(date, steps_count)| StepRecord {
            date,
            steps: steps_count,
            days: steps.len(),
            series: rows.iter().map(|r| r.steps).collect(),
        });
    let nights: Vec<_> = rows
        .iter()
        .filter_map(|r| r.sleep_seconds.filter(|s| *s > 0))
        .collect();
    let sleep = (nights.len() >= 3).then(|| Sleep {
        mean_seconds: nights.iter().sum::<i64>() / nights.len() as i64,
        nights: nights.len(),
    });
    let mut monthly = vec![0; through.map_or(0, |day| day.month() as usize)];
    for row in rows {
        monthly[row.day.month0() as usize] += row.workouts;
    }
    let workouts = monthly.iter().sum();
    let training = (workouts > 0).then(|| Training {
        workouts,
        days: rows.iter().filter(|r| r.workouts > 0).count(),
        monthly,
    });
    Wrapped {
        year,
        current_year,
        through,
        recorded_days: rows.iter().filter(|r| r.recorded).count(),
        calendar: rows.iter().map(|r| r.recorded).collect(),
        step_record,
        sleep,
        training,
    }
}

pub(crate) async fn get(
    State(state): State<AppState>,
    Path((device, period)): Path<(String, String)>,
    Query(q): Query<Options>,
) -> Result<Json<Wrapped>, ApiError> {
    let zone = match q.tz {
        Some(zone) => zone,
        None => state
            .store
            .get_profile(&device)
            .await?
            .map(|p| p.tz)
            .unwrap_or_else(|| "UTC".into()),
    };
    validate_tz(&zone)?;
    let today = state.store.progress_today(&zone).await?;
    let year = if period == "current" {
        today.year()
    } else {
        period
            .parse::<i32>()
            .map_err(|_| ApiError::BadRequest("Invalid year.".into()))?
    };
    if !(1900..=today.year()).contains(&year) {
        return Err(ApiError::BadRequest(
            "Choose this year or an earlier year.".into(),
        ));
    }
    let date = |m, d| {
        NaiveDate::from_ymd_opt(year, m, d)
            .ok_or_else(|| ApiError::BadRequest("Invalid year.".into()))
    };
    let start = date(1, 1)?;
    let year_end = date(12, 31)?;
    let through = today
        .pred_opt()
        .map(|d| d.min(year_end))
        .filter(|d| *d >= start);
    let rows = if let Some(end) = through {
        state
            .store
            .wrapped_days(&device, start, end, &zone, zoop_analytics::ALGO_VERSION)
            .await?
    } else {
        Vec::new()
    };
    Ok(Json(recap(year, today.year(), through, &rows)))
}
