-- NULL means the existing evidence predates temperature coverage checks.
ALTER TABLE sleep_evidence ADD COLUMN skin_temp_samples bigint CHECK (skin_temp_samples >= 0);

-- A single worker run per current device/zone warms its preceding 28 nights.
-- Leave older evidence alone until the worker next visits that period.
WITH latest AS (
    SELECT device_id, tz, formula_version, max(day) AS day FROM recovery_jobs
    WHERE day BETWEEN CURRENT_DATE - 28 AND CURRENT_DATE + 1
    GROUP BY device_id, tz, formula_version
)
UPDATE recovery_jobs j SET generation = generation + 1, available_at = now()
FROM latest l WHERE (j.device_id, j.tz, j.formula_version, j.day)
                 = (l.device_id, l.tz, l.formula_version, l.day);
