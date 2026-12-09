import { dateLabel, duration, number } from "./calendar";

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
  sleep: { mean_seconds: number; nights: number } | null;
  training: { workouts: number; days: number; monthly: number[] } | null;
}

type Graphic =
  | { kind: "calendar"; slots: boolean[] }
  | {
      kind: "bars";
      values: (number | null)[];
      peak?: number;
      dayOffset?: number;
    }
  | { kind: "moon" };

export interface Story {
  id: string;
  heading: string[];
  value: string;
  detail: string;
  footnote: string;
  color: string;
  graphic: Graphic;
}

const days = (n: number) => `${number(n)} ${n === 1 ? "day" : "days"}`;

export function stories(recap: WrappedRecap): Story[] {
  if (!recap.recorded_days) return [];
  const { year, step_record: steps, sleep, training } = recap;
  const cards: Story[] = [
    {
      id: "cover",
      heading: ["Zoop Wrapped"],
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
      heading: ["Your sleep rhythm"],
      value: duration(sleep.mean_seconds),
      detail: "per recorded night",
      footnote: `${number(sleep.nights)} nights · ${year}`,
      color: "#8194dc",
      graphic: { kind: "moon" },
    });
  if (training)
    cards.push({
      id: "training",
      heading: ["Your year", "in training"],
      value: number(training.workouts),
      detail: `${training.workouts === 1 ? "workout" : "workouts"} across ${days(training.days)}`,
      footnote: `Workouts by month · ${year}`,
      color: "#47cf79",
      graphic: { kind: "bars", values: training.monthly },
    });
  return cards;
}
