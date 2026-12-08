-- Use psql -X -qAt with owner_email, tz and through supplied as variables.
-- One owner, one unambiguous strap, no identifiers or raw samples in output.
BEGIN READ ONLY;
SET LOCAL statement_timeout = '15s';
WITH target AS (
    SELECT min(o.device_id) AS device_id
    FROM device_owners o JOIN accounts a ON a.id=o.account_id
    WHERE a.email = lower(:'owner_email')
    HAVING count(*)=1
), nights AS (
    SELECT s.*, e.boundary_complete, e.hr_samples,
           s.metrics->'sleep'->'window' AS win,
           s.metrics->'sleep'->'physiology' AS p
    FROM effective_sleep_sessions s JOIN target USING(device_id)
    LEFT JOIN sleep_evidence e ON e.session_id=s.id AND e.revision=s.revision
    WHERE s.kind='main' AND s.timezone=:'tz'
      AND s.wake_day BETWEEN (:'through')::date-119 AND (:'through')::date
)
SELECT json_build_object(
    'day',n.wake_day,'timezone',n.timezone,
    'version',n.metrics->'sleep'->'algo_version',
    'settled',coalesce(n.boundary_complete,false) AND NOT n.metrics_pending
        AND n.end_ts <= now() AND NOT EXISTS (
            SELECT 1 FROM analysis_jobs j WHERE j.device_id=n.device_id
            AND j.kind='sleep' AND j.tz=n.timezone AND j.day=n.wake_day
            AND j.generation>j.completed_generation
        ),
    'duration_s',n.duration_s,'asleep_s',n.win->'asleep_s',
    'coverage_s',n.win->'coverage_s','hr_samples',coalesce(n.hr_samples,0),
    'temp_samples',(SELECT count(s.skin_temp_c) FROM samples s WHERE s.device_id=n.device_id
                    AND s.ts>=n.start_ts AND s.ts<n.end_ts),
    'hrv_windows',n.p->'hrv_windows',
    'readings',CASE WHEN n.p->>'resting_hr' IS NOT NULL AND n.p->>'hrv_rmssd_ms' IS NOT NULL
                         AND n.p->>'skin_temp_c' IS NOT NULL THEN
       json_build_object('resting_hr',n.p->'resting_hr','hrv',n.p->'hrv_rmssd_ms',
                         'skin_temp',n.p->'skin_temp_c') END
)
FROM nights n ORDER BY n.wake_day;
ROLLBACK;
