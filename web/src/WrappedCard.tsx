import type { Ref } from "react";
import { addDays } from "./calendar";
import type { RecoveryBand, Story } from "./wrappedCards";

const bandColors: Record<RecoveryBand, string> = {
  high: "#47cf79",
  moderate: "#ffca49",
  low: "#ff5d65",
};

function Graphic({
  graphic,
  color,
  year,
}: Pick<Story, "graphic" | "color"> & { year: number }) {
  if (graphic.kind === "readouts")
    return graphic.rows.map(([label, value], i) => (
      <g key={i} transform={`translate(0 ${i * 32})`}>
        <text y="20" fontSize="16" fill="#b3b3b3">
          {label}
        </text>
        <text
          x="312"
          y="20"
          textAnchor="end"
          fontSize="17"
          fontWeight="600"
          fill="#fafafa"
        >
          {value}
        </text>
      </g>
    ));
  if (graphic.kind === "calendar" || graphic.kind === "bands") {
    const offset = (new Date(Date.UTC(year, 0, 1)).getUTCDay() + 6) % 7;
    const pitch = Math.min(
      12,
      312 / Math.max(1, Math.ceil((offset + graphic.slots.length) / 7)),
    );
    return graphic.slots.map((present, i) => (
      <rect
        key={i}
        x={Math.floor((i + offset) / 7) * pitch}
        y={((i + offset) % 7) * pitch}
        width={pitch * 0.8}
        height={pitch * 0.8}
        rx={pitch * 0.13}
        fill={
          typeof present === "string"
            ? bandColors[present]
            : present
              ? color
              : "#242424"
        }
      />
    ));
  }
  if (graphic.kind === "moon") {
    return Array.from({ length: 13 }, (_, i) => {
      const y = 52 * ((i + 0.5) / 6.5 - 1);
      const half = Math.sqrt(Math.max(0, 52 ** 2 - y ** 2));
      const bite =
        Math.abs(y) < 43 ? Math.sqrt(Math.max(0, 46 ** 2 - y ** 2)) : 0;
      return (
        <rect
          key={i}
          x={52 - half}
          y={52 + y}
          width={Math.max(4, Math.min(2 * half, half + 20 - bite))}
          height="4"
          rx="2"
          fill={color}
        />
      );
    });
  }
  const pitch = 312 / Math.max(1, graphic.values.length);
  const max = Math.max(1, ...graphic.values.map((n) => n ?? 0));
  return graphic.values.map((n, i) => {
    if (n === null || n <= 0) return null;
    const height = Math.max(1, (n / max) * 104);
    return (
      <rect
        key={i}
        x={i * pitch}
        y={104 - height}
        width={pitch * 0.77}
        height={height}
        rx={Math.min(2, pitch * 0.3)}
        fill={color}
        opacity={graphic.peak === undefined || graphic.peak === i ? 1 : 0.53}
      />
    );
  });
}

// A stack of grooves, clipped by the edge of the poster. Each chapter has its own silhouette.
export function WrappedGrooves({
  chapter,
  color,
}: {
  chapter: Story["id"];
  color: string;
}) {
  const shape = {
    cover:
      "M -128 0 C -128 -77 -77 -106 0 -106 C 77 -106 128 -77 128 0 C 128 77 77 106 0 106 C -77 106 -128 77 -128 0 Z",
    streak: "M -122 -26 C -62 80 38 110 122 -16",
    load: "M -150 94 L -56 0 L -24 32 L 94 -86 L 150 -30",
    steps: "M -150 94 L -56 0 L -24 32 L 94 -86 L 150 -30",
    sleep: "M -122 -26 C -62 80 38 110 122 -16",
    training:
      "M -140 86 L -72 18 Q -44 -10 -10 -10 L 4 -10 Q 38 -10 66 -38 L 140 -112",
  }[chapter];
  return (
    <g
      aria-hidden="true"
      fill="none"
      stroke={color}
      strokeWidth="1.6"
      opacity=".34"
    >
      {Array.from({ length: 10 }, (_, i) => (
        <path
          key={i}
          d={shape}
          transform={
            chapter === "cover"
              ? `translate(330 12) rotate(-32) scale(${0.35 + i * 0.095})`
              : `translate(300 ${-44 + i * 9})`
          }
        />
      ))}
    </g>
  );
}

// Keep the preview and the exported image on the same drawing, with no external assets.
const posterInk = {
  cover: "#101922",
  streak: "#102019",
  load: "#101c25",
  steps: "#101c25",
  sleep: "#1a1826",
  training: "#102019",
};

export function WrappedCard({
  story,
  year,
  svgRef,
  feedback,
}: {
  story: Story;
  year: number;
  svgRef: Ref<SVGSVGElement>;
  feedback: string;
}) {
  const extra = (story.heading.length - 1) * 36;
  const cover = story.id === "cover";
  const label = [
    story.heading.join(" "),
    story.value,
    story.detail,
    ...(story.graphic.kind === "readouts"
      ? story.graphic.rows.map((r) => r.join(" "))
      : []),
    story.footnote,
  ].join(". ");
  return (
    <svg
      ref={svgRef}
      xmlns="http://www.w3.org/2000/svg"
      width="360"
      height="460"
      viewBox="0 0 360 460"
      tabIndex={-1}
      role="img"
      aria-label={[feedback, label].filter(Boolean).join(" ")}
      fontFamily="Arial, Helvetica, sans-serif"
    >
      <title>{label}</title>
      <rect width="360" height="460" fill={posterInk[story.id]} />
      <WrappedGrooves chapter={story.id} color={story.color} />
      <g
        transform={`translate(24 ${story.heading.length === 2 ? 24 : 42})`}
        fill="#fafafa"
      >
        <text y="22" fontWeight="600" fontSize="18">
          zoop wrapped
        </text>
        {feedback && (
          <text data-feedback="" x="0" y="46" fill={story.color} fontSize="13">
            {feedback}
          </text>
        )}
        {story.heading.map((line, i) => (
          <text
            key={line}
            y={80 + i * 36}
            fontWeight="600"
            fontSize="35"
            letterSpacing="-1.4"
          >
            {line}
          </text>
        ))}
        <text
          y={153 + extra}
          fill={story.color}
          className="wrapped-value"
          fontWeight="700"
          fontSize="59"
          letterSpacing="-2"
        >
          {story.value}
        </text>
        <text y={(cover ? 325 : 195) + extra} fontSize="20">
          {story.detail}
        </text>
        <g transform={`translate(0 ${(cover ? 178 : 225) + extra})`}>
          <g className={`wrapped-art wrapped-art-${story.graphic.kind}`}>
            <Graphic graphic={story.graphic} color={story.color} year={year} />
          </g>
        </g>
        <text y={360 + extra} fill="#b3b3b3" fontSize="13">
          {story.footnote}
        </text>
      </g>
    </svg>
  );
}

export async function cardImage(svg: SVGSVGElement): Promise<Blob> {
  const poster = svg.cloneNode(true) as SVGSVGElement;
  poster.querySelector("[data-feedback]")?.remove();
  poster.setAttribute(
    "aria-label",
    poster.querySelector("title")?.textContent ?? "",
  );
  const drawing = new XMLSerializer().serializeToString(poster);
  const image = new Image();
  image.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(drawing)}`;
  await image.decode();
  // Encode the bounded poster directly. Chromium can defer HTMLCanvasElement.toBlob
  // until the main thread is idle, leaving the active chapter without a share action.
  const canvas = document.createElement("canvas");
  canvas.width = 1080;
  canvas.height = 1380;
  const context = canvas.getContext("2d");
  if (!context) throw new Error("Image export unavailable");
  context.drawImage(image, 0, 0, canvas.width, canvas.height);
  const png = canvas.toDataURL("image/png");
  const prefix = "data:image/png;base64,";
  if (!png.startsWith(prefix)) throw new Error("Image export unavailable");
  const bytes = Uint8Array.from(atob(png.slice(prefix.length)), (c) =>
    c.charCodeAt(0),
  );
  return new Blob([bytes], { type: "image/png" });
}

export function WrappedReadings({
  story,
  year,
}: {
  story: Story;
  year: number;
}) {
  const { graphic } = story;
  if (graphic.kind === "moon" || graphic.kind === "readouts") return null;
  const start = `${year}-01-01`;
  const rows =
    graphic.kind === "calendar" || graphic.kind === "bands"
      ? graphic.slots.map((present, i) => [
          addDays(start, i),
          typeof present === "string"
            ? present
            : present
              ? "Recorded"
              : "No reading",
        ])
      : graphic.values.map((n, i) => [
          graphic.dayOffset === undefined
            ? `${year}-${String(i + 1).padStart(2, "0")}`
            : addDays(start, i + graphic.dayOffset),
          n === null ? "No reading" : n.toLocaleString(),
        ]);
  return (
    <table className="sr-only" aria-label={story.heading.join(" ")}>
      <thead>
        <tr>
          <th>Date</th>
          <th>
            {story.id === "cover"
              ? "Recording"
              : story.id === "streak"
                ? "Recovery"
                : story.id === "steps"
                  ? "Steps"
                  : "Workouts"}
          </th>
        </tr>
      </thead>
      <tbody>
        {rows.map(([date, value]) => (
          <tr key={date}>
            <th scope="row">{date}</th>
            <td>{value}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
