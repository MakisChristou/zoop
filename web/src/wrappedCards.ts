import { addDays, dateLabel, duration, number } from "./calendar";

interface Workout {
  kind: string;
  seconds: number;
}
export type RecoveryBand = "high" | "moderate" | "low";
export interface WrappedRecap {
  year: number;
  current_year: number;
  through: string | null;
  recorded_days: number;
  calendar: boolean[];
  step_record: {
    date: string;
    steps: number;
    days: number;
    series: (number | null)[];
  } | null;
  green_streak?: {
    start: string;
    end: string;
    days: number;
    calendar: (RecoveryBand | null)[];
  } | null;
  biggest_day?: {
    date: string;
    load: number;
    sessions: Workout[];
    next_recovery: number | null;
  } | null;
  sleep: {
    mean_seconds: number;
    nights: number;
    bedtimes?: { weeknight_minute: number; weekend_minute: number } | null;
  } | null;
  training: {
    workouts: number;
    days: number;
    monthly: number[];
    top_sports?: Workout[];
    busiest_month?: number;
  } | null;
}

type Graphic =
  | { kind: "calendar"; slots: boolean[] }
  | {
      kind: "bars";
      values: (number | null)[];
      peak?: number;
      dayOffset?: number;
    }
  | { kind: "bands"; slots: (RecoveryBand | null)[] }
  | { kind: "readouts"; rows: [string, string][] }
  | { kind: "moon" };

export interface Story {
  id: "cover" | "steps" | "sleep" | "training" | "streak" | "load";
  heading: string[];
  value: string;
  detail: string;
  footnote: string;
  color: string;
  graphic: Graphic;
}

export const chapters = {
  cover: "Year",
  steps: "Steps",
  sleep: "Sleep",
  training: "Training",
  streak: "Streak",
  load: "Load",
} as const;

export function recordDates(
  year: number,
  record: NonNullable<WrappedRecap["step_record"]>,
) {
  const others = record.series.flatMap((n, i) =>
    n !== null && n >= 0 && n < record.steps
      ? [addDays(`${year}-01-01`, i)]
      : [],
  );
  if (!others.length) return [];
  return [
    ...new Set([
      others[Math.floor(others.length / 4)],
      record.date,
      others[Math.floor((others.length * 3) / 4)],
    ]),
  ].sort();
}

const days = (n: number) => `${number(n)} ${n === 1 ? "day" : "days"}`;

function clock(minute: number) {
  return [Math.floor(minute / 60), minute % 60]
    .map((n) => String(n).padStart(2, "0"))
    .join(":");
}

function workoutRows(sessions: Workout[]): [string, string][] {
  return sessions.map((s) => [
    s.kind === "resistance"
      ? "Strength training"
      : s.kind === "walk"
        ? "Walk"
        : "Activity",
    duration(s.seconds),
  ]);
}

export function stories(recap: WrappedRecap): Story[] {
  if (!recap.recorded_days) return [];
  const { year, step_record: steps, sleep, training } = recap;
  const cards: Story[] = [
    {
      id: "cover",
      heading: ["Your year", "in motion."],
      value: String(year),
      detail: `${number(recap.recorded_days)} recorded ${recap.recorded_days === 1 ? "day" : "days"}`,
      footnote: recap.through ? `Through ${dateLabel(recap.through)}` : "",
      color: "#479eea",
      graphic: { kind: "calendar", slots: recap.calendar },
    },
  ];
  if (steps) {
    const first = steps.series.findIndex((n) => n !== null);
    let end = steps.series.length;
    while (end > 0 && steps.series[end - 1] === null) end--;
    const values = first >= 0 ? steps.series.slice(first, end) : [];
    cards.push({
      id: "steps",
      heading: ["Your biggest", "step day"],
      value: number(steps.steps),
      detail: `steps on ${dateLabel(steps.date)}`,
      footnote: `${days(steps.days)} with step counts · ${year}`,
      color: "#479eea",
      graphic: {
        kind: "bars",
        values,
        peak: values.indexOf(steps.steps),
        dayOffset: first,
      },
    });
  }
  if (sleep)
    cards.push({
      id: "sleep",
      heading: ["Your sleep", "rhythm"],
      value: `${Math.floor(Math.round(sleep.mean_seconds / 60) / 60)}h ${Math.round(sleep.mean_seconds / 60) % 60}m`,
      detail: "per recorded night",
      footnote: `${number(sleep.nights)} nights · ${year}`,
      color: "#8194dc",
      graphic: sleep.bedtimes
        ? {
            kind: "readouts",
            rows: [
              ["Sun–Thu bedtime", clock(sleep.bedtimes.weeknight_minute)],
              ["Fri–Sat bedtime", clock(sleep.bedtimes.weekend_minute)],
            ],
          }
        : { kind: "moon" },
    });
  const streak = recap.green_streak;
  if (streak)
    cards.push({
      id: "streak",
      heading: ["Your green", "streak"],
      value: days(streak.days),
      detail:
        streak.start === streak.end
          ? dateLabel(streak.start)
          : `${dateLabel(streak.start)} – ${dateLabel(streak.end)}`,
      footnote: `Longest run of green mornings · ${year}`,
      color: "#47cf79",
      graphic: { kind: "bands", slots: streak.calendar },
    });
  const peak = recap.biggest_day;
  if (peak) {
    const rows = workoutRows(peak.sessions.slice(0, 2));
    if (peak.sessions.length > 2)
      rows.push(["More workouts", number(peak.sessions.length - 2)]);
    if (!rows.length) rows.push(["Recorded workouts", "0"]);
    cards.push({
      id: "load",
      heading: ["Your biggest day"],
      value: number(peak.load, 1),
      detail: `Daily load on ${dateLabel(peak.date)}`,
      footnote:
        peak.next_recovery == null
          ? String(year)
          : `Next morning’s recovery · ${peak.next_recovery}%`,
      color: "#479eea",
      graphic: { kind: "readouts", rows },
    });
  }
  if (training)
    cards.push({
      id: "training",
      heading: ["You made time", "to train."],
      value: number(training.workouts),
      detail: `${training.workouts === 1 ? "workout" : "workouts"} across ${days(training.days)}`,
      footnote: training.busiest_month
        ? `Most workouts · ${dateLabel(`${year}-${String(training.busiest_month).padStart(2, "0")}-01`, { month: "long" })}`
        : `Workouts by month · ${year}`,
      color: "#47cf79",
      graphic: training.top_sports?.length
        ? { kind: "readouts", rows: workoutRows(training.top_sports) }
        : { kind: "bars", values: training.monthly },
    });
  return cards;
}
