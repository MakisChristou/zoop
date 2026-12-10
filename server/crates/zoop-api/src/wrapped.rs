//! Personalized recap of completed local days. Nothing is published or stored by viewing it.
use crate::{AppState, error::ApiError, query::validate_tz};
use axum::{
    Json,
    extract::{Path, Query, State},
};
use chrono::{Datelike, NaiveDate, Timelike};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use zoop_storage::{WrappedDay, WrappedWorkout};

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
    green_streak: Option<GreenStreak>,
    biggest_day: Option<BiggestDay>,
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
    bedtimes: Option<Bedtimes>,
}
#[derive(Debug, Serialize)]
struct Training {
    workouts: i64,
    days: usize,
    monthly: Vec<i64>,
    top_sports: Vec<WrappedWorkout>,
    busiest_month: usize,
}

#[derive(Debug, Serialize)]
struct Bedtimes {
    weeknight_minute: u32,
    weekend_minute: u32,
}

#[derive(Debug, Serialize)]
struct GreenStreak {
    start: NaiveDate,
    end: NaiveDate,
    days: usize,
    /// Recovery bands aligned with the recording calendar. Null means no score.
    calendar: Vec<Option<String>>,
}

#[derive(Debug, Serialize)]
struct BiggestDay {
    date: NaiveDate,
    load: f32,
    sessions: Vec<WrappedWorkout>,
    next_recovery: Option<u8>,
}

type Scores = BTreeMap<NaiveDate, (u8, String)>;

fn green_streak(rows: &[WrappedDay], scores: &Scores) -> Option<GreenStreak> {
    let calendar: Vec<_> = rows
        .iter()
        .map(|r| scores.get(&r.day).map(|(_, band)| band.clone()))
        .collect();
    let (mut length, mut best, mut end) = (0, 0, 0);
    for (index, band) in calendar.iter().enumerate() {
        if band.as_deref() == Some("high") {
            length += 1;
            if length > best {
                best = length;
                end = index;
            }
        } else {
            length = 0;
        }
    }
    (best > 0).then(|| GreenStreak {
        start: rows[end + 1 - best].day,
        end: rows[end].day,
        days: best,
        calendar,
    })
}

fn bedtimes(rows: &[WrappedDay]) -> Option<Bedtimes> {
    let (mut weeknight, mut weekend) = (Vec::new(), Vec::new());
    for onset in rows.iter().filter_map(|row| row.onset) {
        // Anchor at local noon so after-midnight bedtimes stay with the preceding evening.
        let evening = onset - chrono::Duration::hours(12);
        let minute = evening.hour() * 60 + evening.minute();
        if matches!(
            evening.weekday(),
            chrono::Weekday::Fri | chrono::Weekday::Sat
        ) {
            weekend.push(minute);
        } else {
            weeknight.push(minute);
        }
    }
    fn median(slots: &mut [u32]) -> Option<u32> {
        if slots.len() < 3 {
            return None;
        }
        slots.sort_unstable();
        let mid = (slots[(slots.len() - 1) / 2] + slots[slots.len() / 2]).div_ceil(2);
        Some((mid + 720) % 1440)
    }
    Some(Bedtimes {
        weeknight_minute: median(&mut weeknight)?,
        weekend_minute: median(&mut weekend)?,
    })
}

fn peak_day(rows: &[WrappedDay]) -> Option<(&WrappedDay, f32)> {
    let measured = rows
        .iter()
        .filter_map(|r| r.load.filter(|n| n.is_finite()).map(|n| (r, n)));
    if measured.clone().count() < 2 {
        return None;
    }
    measured
        .rev()
        .filter(|(_, n)| *n > 0.0)
        .max_by(|a, b| a.1.total_cmp(&b.1))
}

fn recap(
    year: i32,
    current_year: i32,
    through: Option<NaiveDate>,
    rows: &[WrappedDay],
    scores: &Scores,
) -> Wrapped {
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
        bedtimes: bedtimes(rows),
    });
    let mut monthly = vec![0; through.map_or(0, |day| day.month() as usize)];
    for row in rows {
        monthly[row.day.month0() as usize] += row.workouts;
    }
    let workouts = monthly.iter().sum();
    let training = (workouts > 0).then(|| {
        let mut totals: BTreeMap<&str, i64> = BTreeMap::new();
        for row in rows {
            for session in &row.sessions.0 {
                *totals.entry(&session.kind).or_default() += session.seconds;
            }
        }
        let mut top_sports: Vec<_> = totals
            .into_iter()
            .map(|(kind, seconds)| WrappedWorkout {
                kind: kind.to_owned(),
                seconds,
            })
            .collect();
        top_sports.sort_by_key(|s| std::cmp::Reverse(s.seconds));
        top_sports.truncate(3);
        Training {
            top_sports,
            busiest_month: monthly
                .iter()
                .enumerate()
                .rev()
                .max_by_key(|(_, n)| *n)
                .map_or(1, |(i, _)| i + 1),
            workouts,
            days: rows.iter().filter(|r| r.workouts > 0).count(),
            monthly,
        }
    });
    Wrapped {
        year,
        current_year,
        through,
        recorded_days: rows.iter().filter(|r| r.recorded).count(),
        calendar: rows.iter().map(|r| r.recorded).collect(),
        step_record,
        green_streak: green_streak(rows, scores),
        biggest_day: peak_day(rows).map(|(r, load)| BiggestDay {
            date: r.day,
            load,
            sessions: r.sessions.0.clone(),
            next_recovery: r
                .day
                .succ_opt()
                .and_then(|next| scores.get(&next))
                .map(|(score, _)| *score),
        }),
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
            .wrapped_days(
                &device,
                start,
                end,
                &zone,
                zoop_analytics::ALGO_VERSION,
                zoop_analytics::WORKOUT_ALGO_VERSION,
            )
            .await?
    } else {
        Vec::new()
    };
    let mut scores = Scores::new();
    if let (Some(first), Some(end)) = (rows.iter().find(|r| r.recorded), through) {
        let mut ranges = vec![(first.day, end)];
        if let Some(next) = end.succ_opt()
            && next < today
            && peak_day(&rows).is_some_and(|(r, _)| r.day == end)
        {
            ranges.push((next, next));
        }
        for (from, to) in ranges {
            for row in zoop_core::daily_recovery_history(&state.store, &device, from, to, &zone)
                .await?
                .unwrap_or_default()
            {
                if let (Some(score), Some(band)) = (row.recovery.score, row.recovery.band) {
                    scores.insert(row.day, (score, band));
                }
            }
        }
    }
    Ok(Json(recap(year, today.year(), through, &rows, &scores)))
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::{Duration, NaiveDateTime};

    fn dates() -> Vec<WrappedDay> {
        let start = NaiveDate::from_ymd_opt(2024, 1, 1).unwrap();
        (0..20)
            .map(|i| WrappedDay {
                day: start + Duration::days(i),
                recorded: true,
                steps: None,
                workouts: 0,
                sessions: sqlx::types::Json(vec![]),
                onset: None,
                sleep_seconds: None,
                load: None,
            })
            .collect()
    }

    #[test]
    fn green_runs_break_on_missing_and_non_green_mornings_and_keep_earliest_tie() {
        let rows = dates();
        let scores = [
            (0, "high"),
            (1, "high"),
            (3, "high"),
            (4, "high"),
            (5, "low"),
            (6, "high"),
            (7, "moderate"),
        ]
        .into_iter()
        .map(|(i, band)| (rows[i].day, (80, band.to_owned())))
        .collect();
        let best = green_streak(&rows, &scores).unwrap();
        assert_eq!(
            (best.start, best.end, best.days),
            (rows[0].day, rows[1].day, 2)
        );
        assert_eq!(best.calendar[2], None);
        assert!(green_streak(&rows, &Scores::new()).is_none());
    }

    #[test]
    fn load_needs_two_readings_and_only_pairs_the_next_calendar_morning() {
        let mut rows = dates();
        rows[0].load = Some(16.0);
        assert!(peak_day(&rows).is_none());
        rows[4].load = Some(16.0);
        let mut scores = Scores::from([(rows[2].day, (71, "high".into()))]);
        let result = |scores: &Scores| {
            recap(2024, 2024, Some(rows[19].day), &rows, scores)
                .biggest_day
                .unwrap()
        };
        assert_eq!(result(&scores).date, rows[0].day);
        assert_eq!(result(&scores).next_recovery, None);
        scores.insert(rows[1].day, (0, "low".into()));
        assert_eq!(result(&scores).next_recovery, Some(0));
    }

    #[test]
    fn median_bedtimes_cross_midnight_and_require_three_evenings_in_each_group() {
        let mut rows = dates();
        for (row, time) in rows.iter_mut().zip([
            "2024-01-01T23:55",
            "2024-01-03T00:05",
            "2024-01-03T23:59",
            "2024-01-06T00:45",
            "2024-01-07T01:00",
        ]) {
            row.onset = Some(NaiveDateTime::parse_from_str(time, "%Y-%m-%dT%H:%M").unwrap());
        }
        assert!(bedtimes(&rows).is_none());
        rows[12].onset =
            Some(NaiveDateTime::parse_from_str("2024-01-12T23:59", "%Y-%m-%dT%H:%M").unwrap());
        let times = bedtimes(&rows).unwrap();
        assert_eq!((times.weeknight_minute, times.weekend_minute), (1439, 45));
    }
}
