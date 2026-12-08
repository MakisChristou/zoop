use super::*;
use chrono::Duration;

fn date(offset: i64) -> NaiveDate {
    NaiveDate::from_ymd_opt(2024, 3, 1).unwrap() + Duration::days(offset)
}

fn night(offset: i64) -> Night {
    Night {
        day: date(offset),
        timezone: "UTC".into(),
        version: Some(ALGO_VERSION),
        settled: true,
        duration_s: 28_800,
        asleep_s: Some(26_000),
        coverage_s: Some(28_800),
        hr_samples: 28_800,
        temp_samples: 28_800,
        hrv_windows: Some(96),
        readings: Some(Measurements {
            resting_hr: 55.0,
            hrv: 70.0,
            skin_temp: 34.0,
        }),
    }
}

fn shifted() -> Night {
    Night {
        readings: Some(Measurements {
            resting_hr: 65.0,
            hrv: 40.0,
            skin_temp: 35.0,
        }),
        ..night(0)
    }
}

fn check(n: Night) -> Outcome {
    let rows = (-28..0).map(night).chain([n]);
    assess(&index(rows).unwrap(), date(0))
}

#[test]
fn interpolates_between_ordered_values() {
    let v = vec![30.0, 10.0, 20.0, 0.0];
    assert!((quantile(v.clone(), LOWER) - 3.0).abs() < 1e-10);
    assert!((quantile(v, UPPER) - 27.0).abs() < 1e-10);
}

#[test]
fn requires_all_three_in_the_expected_direction_and_excludes_ties() {
    assert_eq!(check(shifted()), Outcome::Unusual);
    assert_eq!(check(night(0)), Outcome::Quiet);
    for (hr, hrv, temp) in [
        (55., 40., 35.),
        (65., 70., 35.),
        (65., 40., 34.),
        (65., 40., 32.),
    ] {
        let readings = Some(Measurements {
            resting_hr: hr,
            hrv,
            skin_temp: temp,
        });
        assert_eq!(
            check(Night {
                readings,
                ..night(0)
            }),
            Outcome::Quiet
        );
    }
}

#[test]
fn current_missing_incomplete_or_unreliable_never_returns_quiet() {
    for n in [
        Night {
            settled: false,
            ..shifted()
        },
        Night {
            version: None,
            ..shifted()
        },
        Night {
            version: Some(ALGO_VERSION - 1),
            ..shifted()
        },
        Night {
            readings: None,
            ..shifted()
        },
        Night {
            hr_samples: 0,
            ..shifted()
        },
        Night {
            temp_samples: 1,
            ..shifted()
        },
        Night {
            hrv_windows: Some(47),
            ..shifted()
        },
        Night {
            coverage_s: Some(28_679),
            ..shifted()
        },
        Night {
            asleep_s: Some(MIN_SLEEP_S - 1),
            ..shifted()
        },
    ] {
        assert_eq!(check(n), Outcome::Insufficient);
    }
    let mut bad = shifted();
    bad.readings.as_mut().unwrap().hrv = f64::NAN;
    assert_eq!(check(bad), Outcome::Insufficient);
}

#[test]
fn exactly_21_matched_nights_including_day_minus_28_no_future_leakage() {
    let mut d = index((-35..=-8).map(night).chain([shifted(), night(1)])).unwrap();
    assert_eq!(assess(&d, date(0)), Outcome::Unusual);
    d.get_mut(&date(-28)).unwrap().temp_samples = 0;
    assert_eq!(assess(&d, date(0)), Outcome::Insufficient);
    assert_eq!(assess(&d, date(-1)), Outcome::Insufficient);
}

#[test]
fn refuses_duplicate_dates_mixed_zones_and_empty_input() {
    assert!(index([night(0), night(0)]).is_err());
    assert!(
        index([
            night(0),
            Night {
                timezone: "Pacific/Auckland".into(),
                ..night(1)
            }
        ])
        .is_err()
    );
    assert!(index([]).is_err());
}

#[test]
fn backfill_is_order_independent_and_corrected_values_are_rechecked() {
    let mut rows: Vec<_> = (-21..0).map(night).chain([shifted()]).collect();
    rows.reverse();
    let mut days = index(rows).unwrap();
    assert_eq!(assess(&days, date(0)), Outcome::Unusual);
    days.insert(date(0), night(0));
    assert_eq!(assess(&days, date(0)), Outcome::Quiet);
}
