//! Calendar-year recap of device recordings, effective main sleeps and workouts.
use crate::{PostgresStore, StorageError, StorageResult, StoreOperation};
use chrono::NaiveDate;
use sqlx::FromRow;

/// A finished effective session, including edits to its type or boundaries.
#[derive(Debug, Clone, serde::Deserialize, serde::Serialize)]
pub struct WrappedWorkout {
    /// Effective activity kind.
    pub kind: String,
    /// Elapsed session time.
    pub seconds: i64,
}

/// One local date. An absent step measurement stays distinct from a recorded zero.
#[derive(Debug, FromRow)]
pub struct WrappedDay {
    /// Local date in the requested time zone.
    pub day: NaiveDate,
    /// Whether this date has sensor samples, usable main sleep, or a finished workout.
    pub recorded: bool,
    /// Walking-filtered steps from the dashboard's daily summary.
    pub steps: Option<i64>,
    /// Time asleep in the effective main sleep ending on this date.
    pub sleep_seconds: Option<i64>,
    /// Active, processed workouts starting on this date.
    pub workouts: i64,
    /// Completed workouts in start-time order.
    pub sessions: sqlx::types::Json<Vec<WrappedWorkout>>,
    /// Local time the effective main sleep started.
    pub onset: Option<chrono::NaiveDateTime>,
    /// Canonical daily load for the current workout algorithm.
    pub load: Option<f32>,
}

impl PostgresStore {
    /// Reads one bounded calendar period from the same projections as the dashboard.
    /// # Errors
    /// Invalid range or a database error.
    pub async fn wrapped_days(
        &self,
        device: &str,
        from: NaiveDate,
        through: NaiveDate,
        tz: &str,
        sleep_version: i32,
        workout_version: i32,
    ) -> StorageResult<Vec<WrappedDay>> {
        if (through - from).num_days() > 365 || through < from {
            return Err(StorageError::InvalidQuery(
                "Choose a single calendar year.".into(),
            ));
        }
        let query = format!(
            r#"
WITH dates AS (SELECT $2::date + i AS day FROM generate_series(0,$3::date-$2::date) i),
recorded AS MATERIALIZED (
    SELECT day FROM dates WHERE EXISTS (
        SELECT 1 FROM samples WHERE device_id=$1
          AND ts>=day::timestamp AT TIME ZONE $4 AND ts<(day+1)::timestamp AT TIME ZONE $4)),
activity AS MATERIALIZED (
    SELECT r.day, s.steps_walking FROM recorded r
    CROSS JOIN LATERAL refresh_day_summary($1,$4,r.day) s),
sleep AS (
    SELECT day, start_ts AT TIME ZONE $4 AS onset, (metrics #>> '{{sleep,window,asleep_s}}')::bigint AS seconds
    FROM ({}) nights WHERE complete AND NOT pending AND NOT day_pending
      AND (metrics #>> '{{sleep,window,asleep_s}}')::bigint BETWEEN 1 AND duration_s
      AND duration_s - (metrics #>> '{{sleep,window,coverage_s}}')::bigint <= 120),
sessions AS (
    SELECT (start_ts AT TIME ZONE $4)::date AS day, count(*) AS workouts,
           jsonb_agg(jsonb_build_object('kind',kind,'seconds',duration_s) ORDER BY start_ts,id) AS sessions
    FROM workout_sessions WHERE device_id=$1 AND status='active' AND NOT metrics_pending
      AND start_ts>=$2::date::timestamp AT TIME ZONE $4
      AND start_ts<($3::date+1)::timestamp AT TIME ZONE $4 AND end_ts<=now()
    GROUP BY 1)
SELECT dates.day, (a.day IS NOT NULL OR s.seconds>0 OR w.day IS NOT NULL) IS TRUE AS recorded,
    a.steps_walking AS steps, NULLIF(s.seconds,0) AS sleep_seconds, coalesce(w.workouts,0) AS workouts,
    coalesce(w.sessions,'[]'::jsonb) AS sessions, s.onset, st.load
FROM dates LEFT JOIN activity a USING(day) LEFT JOIN sleep s USING(day)
LEFT JOIN sessions w USING(day)
LEFT JOIN strains st ON st.device_id=$1 AND st.day=a.day AND st.algo_version=coalesce(
    (SELECT max(j.algo_version) FROM analysis_jobs j WHERE j.device_id=$1 AND j.kind='workout'
     AND j.day=a.day AND j.tz=$4 AND j.completed_generation>0 AND j.algo_version<=$6),1)
ORDER BY dates.day
"#,
            include_str!("insight_snapshot.sql")
        );
        sqlx::query_as(&query)
            .bind(device)
            .bind(from)
            .bind(through)
            .bind(tz)
            .bind(sleep_version)
            .bind(workout_version)
            .fetch_all(self.pool())
            .await
            .map_err(|error| StorageError::unavailable(StoreOperation::Wrapped, error))
    }
}
