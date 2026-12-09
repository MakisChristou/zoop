//! Personal percentiles for one optional overnight observation in Morning insights.
//! Hyndman & Fan (1996), doi:10.1080/00031305.1996.10473566, quantile type 7.
//! The three-way rule is a research hypothesis, not a published clinical cutoff.
//! See JMIR 2024, doi:10.2196/47879, on limitations of wearable flu detection.
use chrono::NaiveDate;
use serde::Deserialize;
use std::collections::BTreeMap;
use std::io;
use zoop_analytics::{ALGO_VERSION, insights::BASELINE_DAYS};
use zoop_storage::{InsightNight, InsightSnapshot};

#[cfg(test)]
mod tests;

const MIN_NIGHTS: usize = 21;
const MIN_SLEEP_S: u32 = 4 * 3600;
const MIN_COVERAGE: f64 = 0.90;
const HRV_BIN_S: u32 = 300;
const MAX_MISSING_S: u32 = 120;
const LOWER: f64 = 0.10;
const UPPER: f64 = 0.90;

#[derive(Debug, Deserialize, Clone, Copy)]
struct Measurements {
    resting_hr: f64,
    hrv: f64,
    skin_temp: f64,
}

/// One device's main sleep with matched coverage evidence.
#[derive(Debug, Deserialize, Clone)]
pub struct Night {
    day: NaiveDate,
    timezone: String,
    version: Option<i32>,
    settled: bool,
    duration_s: u32,
    asleep_s: Option<u32>,
    coverage_s: Option<u32>,
    hr_samples: u32,
    temp_samples: u32,
    hrv_windows: Option<u32>,
    readings: Option<Measurements>,
}

impl Night {
    fn eligible(&self) -> Option<Measurements> {
        let m = self.readings?;
        let duration = self.duration_s;
        let sleep = self.asleep_s?;
        let covered = self.coverage_s?;
        let enough = |count: u32| {
            count <= duration && f64::from(count) >= MIN_COVERAGE * f64::from(duration)
        };
        (self.settled
            && self.version == Some(ALGO_VERSION)
            && (MIN_SLEEP_S..=duration).contains(&sleep)
            && covered <= duration
            && duration - covered <= MAX_MISSING_S
            && enough(self.hr_samples)
            && enough(self.temp_samples)
            && self.hrv_windows? >= duration.div_ceil(HRV_BIN_S).div_ceil(2)
            && [m.resting_hr, m.hrv, m.skin_temp]
                .iter()
                .all(|v| v.is_finite() && *v > 0.0))
        .then_some(m)
    }
}

/// Descriptive result. Only the unusual case has an on-screen representation.
#[derive(Debug, PartialEq)]
pub enum Outcome {
    /// Insufficient recording quality or baseline.
    Insufficient,
    /// The three comparisons did not coincide.
    Quiet,
    /// All three readings fell outside their respective bands.
    Unusual,
}

// Each replay accepts one device and one time zone. Duplicate dates are ambiguous.
fn index(nights: impl IntoIterator<Item = Night>) -> io::Result<BTreeMap<NaiveDate, Night>> {
    let mut days = BTreeMap::<NaiveDate, Night>::new();
    for night in nights {
        if night.timezone.is_empty()
            || days
                .values()
                .next()
                .is_some_and(|n| n.timezone != night.timezone)
            || days.insert(night.day, night).is_some()
        {
            return Err(io::Error::other(
                "expected one timezone and one main sleep per day",
            ));
        }
    }
    if days.is_empty() {
        return Err(io::Error::other("no eligible device or no input rows"));
    }
    Ok(days)
}

fn quantile(mut data: Vec<f64>, p: f64) -> f64 {
    data.sort_unstable_by(f64::total_cmp);
    let rank = (data.len() - 1) as f64 * p;
    let a = data[rank.floor() as usize];
    let b = data[rank.ceil() as usize];
    a + rank.fract() * (b - a)
}

fn assess(days: &BTreeMap<NaiveDate, Night>, day: NaiveDate) -> Outcome {
    let Some(today) = days.get(&day).and_then(Night::eligible) else {
        return Outcome::Insufficient;
    };
    let prior: Vec<_> = days
        .range(..day)
        .rev()
        .take_while(|(d, _)| day.signed_duration_since(**d).num_days() <= BASELINE_DAYS)
        .filter_map(|(_, n)| n.eligible())
        .collect();
    if prior.len() < MIN_NIGHTS {
        return Outcome::Insufficient;
    }
    let threshold =
        |field: fn(&Measurements) -> f64, p| quantile(prior.iter().map(field).collect(), p);
    if today.resting_hr > threshold(|m| m.resting_hr, UPPER)
        && today.hrv < threshold(|m| m.hrv, LOWER)
        && today.skin_temp > threshold(|m| m.skin_temp, UPPER)
    {
        Outcome::Unusual
    } else {
        Outcome::Quiet
    }
}

/// Replays corrected nights in date order using only earlier dates as reference.
/// # Errors
/// Rejects empty input, duplicate dates and mixed time zones.
pub fn replay_overnight(
    nights: impl IntoIterator<Item = Night>,
) -> io::Result<BTreeMap<NaiveDate, Outcome>> {
    let days = index(nights)?;
    Ok(days.keys().map(|day| (*day, assess(&days, *day))).collect())
}

fn record(row: &InsightNight) -> Option<Night> {
    let sleep = row.metrics.get("sleep")?;
    let window = sleep.get("window")?;
    let physiology = sleep.get("physiology")?;
    let count = |v: &serde_json::Value| u32::try_from(v.as_u64()?).ok();
    Some(Night {
        day: row.day,
        timezone: row.timezone.clone(),
        version: i32::try_from(sleep.get("algo_version")?.as_i64()?).ok(),
        settled: row.complete && !row.pending && !row.day_pending && row.overnight_settled,
        duration_s: row.duration_s.try_into().ok()?,
        asleep_s: count(window.get("asleep_s")?),
        coverage_s: count(window.get("coverage_s")?),
        hr_samples: row.hr_samples.try_into().ok()?,
        temp_samples: row.skin_temp_samples?.try_into().ok()?,
        hrv_windows: count(physiology.get("hrv_windows")?),
        readings: Some(Measurements {
            resting_hr: physiology.get("resting_hr")?.as_f64()?,
            hrv: physiology.get("hrv_rmssd_ms")?.as_f64()?,
            skin_temp: physiology.get("skin_temp_c")?.as_f64()?,
        }),
    })
}

pub(crate) fn outcome(day: NaiveDate, tz: &str, snapshot: &InsightSnapshot) -> Outcome {
    if snapshot.pending
        || snapshot
            .nights
            .iter()
            .any(|row| row.day_count != 1 || row.timezone != tz)
    {
        return Outcome::Insufficient;
    }
    index(snapshot.nights.iter().filter_map(record))
        .map_or(Outcome::Insufficient, |days| assess(&days, day))
}
