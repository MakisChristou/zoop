# Overnight signals replay

This offline example shares the comparison used by the private Morning
insights endpoint. On iPhone, the Today card explains unusual overnight readings.
Tapping its heading opens Morning insights.
A quiet or missing result provides no reassurance about health.

Today offers **Feel fine**, **Feel off** and **Skip** only for unusual mornings.
Saving or skipping hides the prompt for that day. Skipping records no answer.
In Morning insights you can add or change today’s answer and read past entries.
The private server journal stores your answer and report time for that wake date.
You can compare these notes with your readings. Recovery scores and alert thresholds
use sensor data independently of this journal. Account deletion removes the entries.

Turn on **Morning heads-up** in Profile → Notifications to try a local alert.
Zoop checks while iOS lets the app run. A notification requires a settled night
ending after opt-in, on the current local day, within the past three hours and
between 05:00 and 15:00 local time. Repeated and adjacent flagged mornings
stay quiet after the first notification. A correction to an already observed
quiet morning stays in the chart. The lock screen displays a generic prompt;
the readings appear inside Zoop.

## What this checks

Compare each main sleep with the previous 28 **calendar days** in the same
time zone. Require 21 usable nights with all three readings together. An
unusual result requires resting heart rate and mean skin temperature above
their respective 90th percentiles and HRV (RMSSD) below its 10th percentile.
Ties stay quiet. Quantiles use linear interpolation
([Hyndman and Fan, type 7](https://doi.org/10.1080/00031305.1996.10473566)).
The window, percentiles and combination are hypotheses for evaluation.

Each included night must have a confirmed sleep boundary, settled analysis,
the current sleep algorithm, four hours asleep, at most two minutes of missing
coverage, heart rate and skin temperature for at least 90% of the sleep window,
and HRV in at least half the five-minute windows. Duplicate wake dates and
mixed time zones abort the replay. A missing night never contributes a zero.

## Run privately

Build from the server workspace with `cargo build -p zoop-core --example overnight_signals`.
Use an authorized read-only database session. Run `nights.sql` with psql
variables `owner_email`, `tz` (IANA time zone) and `through` (ISO date).
Use `-X -qAt -v ON_ERROR_STOP=1` and pipe stdout directly into
`target/debug/examples/overnight_signals`. The query requires exactly one
owned device and selects up to 120 calendar days. Never combine exports from
different devices or accounts. Keep inputs and dated results private.

Each output line contains only a wake date and one of `Insufficient`, `Quiet`
or `Unusual`. The replay uses the current corrected records, excluding later
wake dates. It cannot reconstruct when a late upload was originally available.

## Prospective evaluation

Freeze the rule before collecting new observations. Log prospective comparisons
privately with consent and compare them with independently recorded symptoms,
including days without symptoms. Track unassessable nights, alerts per 30
symptom-free nights, missed episodes and lead time. Check training, travel,
alcohol, device changes, and nearly constant baselines. Do not select thresholds
on the same episodes used to report accuracy. Confirm usefulness on additional
people and episodes before considering notifications.

These changes have many causes. A wrist sensor cannot identify influenza.
See the [2024 influenza cohort study](https://doi.org/10.2196/47879).
