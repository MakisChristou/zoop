import {
  CalendarDays,
  ChevronLeft,
  ChevronRight,
  Download,
  Share2,
  RotateCcw,
  X,
} from "lucide-react";
import { useEffect, useRef, useState, type RefObject } from "react";
import { dateLabel } from "./calendar";
import { endpoint } from "./data";
import { useRead } from "./hooks";
import { LoadingBar } from "./Loading";
import {
  WrappedCard,
  WrappedReadings,
  WrappedGrooves,
  cardImage,
} from "./WrappedCard";
import {
  chapters,
  recordDates,
  stories,
  type WrappedRecap,
} from "./wrappedCards";
import "./wrapped.css";

export function WrappedEntry({ device }: { device: string }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        className="wrapped-entry"
        aria-label="Zoop Wrapped"
        aria-haspopup="dialog"
        onClick={() => setOpen(true)}
      >
        <CalendarDays size={15} aria-hidden="true" />
        <span>Wrapped</span>
      </button>
      {open && <WrappedDialog device={device} close={() => setOpen(false)} />}
    </>
  );
}

function WrappedDialog({
  device,
  close,
}: {
  device: string;
  close: () => void;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [year, setYear] = useState<number | null>(null);
  const [retry, setRetry] = useState(0);
  const [position, setPosition] = useState(0);
  const svg = useRef<SVGSVGElement>(null);
  const [picked, setPicked] = useState<string | null>(null);
  const touch = useRef<{ x: number; y: number } | null>(null);
  const request = useRead<WrappedRecap>(
    endpoint(device, `wrapped/${year ?? "current"}`),
    retry,
  );
  const recap = request.data;
  const cards = recap ? stories(recap) : [];
  const page = Math.min(position, Math.max(0, cards.length - 1));
  const selected = cards[page];
  const last = page === cards.length - 1;
  const shownYear = year ?? recap?.year;
  const record = recap?.step_record;
  const dates =
    selected?.id === "steps" && recap && record
      ? recordDates(recap.year, record)
      : [];
  const guessing = dates.length > 1 && picked === null;
  const feedback =
    picked && picked !== "skip"
      ? picked === record?.date
        ? "You remembered."
        : "Here’s the record."
      : "";
  useEffect(() => {
    if (picked !== null) svg.current?.focus({ preventScroll: true });
  }, [picked]);
  function replay() {
    setPicked(null);
    setPosition(0);
    dialog.current
      ?.querySelector<HTMLButtonElement>(".wrapped-progress button")
      ?.focus();
  }
  const go = (delta: number) =>
    setPosition(Math.max(0, Math.min(cards.length - 1, page + delta)));
  function changeYear(delta: number) {
    if (shownYear === undefined) return;
    setPosition(0);
    setPicked(null);
    setYear(shownYear + delta);
  }
  useEffect(() => {
    const node = dialog.current;
    const opener =
      document.activeElement instanceof HTMLElement
        ? document.activeElement
        : null;
    node?.showModal();
    return () => {
      node?.close();
      if (opener?.isConnected) opener.focus();
    };
  }, []);
  return (
    <dialog
      className="wrapped-dialog"
      ref={dialog}
      aria-label="Zoop Wrapped"
      onCancel={(event) => {
        event.preventDefault();
        close();
      }}
      onKeyDown={(event) => {
        if (event.altKey || event.ctrlKey || event.metaKey) return;
        if (event.key === "ArrowLeft" || event.key === "ArrowRight") {
          event.preventDefault();
          go(event.key === "ArrowLeft" ? -1 : 1);
        }
      }}
    >
      <div className="wrapped-toolbar">
        <button onClick={close} aria-label="Close Wrapped">
          <X size={20} />
        </button>
        <span className="wrapped-spacer" />
        <button
          onClick={() => changeYear(-1)}
          disabled={shownYear === undefined || shownYear <= 1900}
          aria-label="Previous year"
        >
          <ChevronLeft size={18} />
        </button>
        <span>{shownYear ?? "—"}</span>
        <button
          onClick={() => changeYear(1)}
          disabled={!recap || recap.year >= recap.current_year}
          aria-label="Next year"
        >
          <ChevronRight size={18} />
        </button>
      </div>
      {request.loading && <LoadingBar label="Loading Wrapped" />}
      {request.error && (
        <div role="alert" className="wrapped-status">
          <p>Couldn’t load your year.</p>
          <button onClick={() => setRetry((n) => n + 1)}>Retry</button>
        </div>
      )}
      {recap && !selected && (
        <p className="wrapped-status">No recorded days in {recap.year}.</p>
      )}
      {recap && selected && (
        <>
          <nav className="wrapped-progress" aria-label="Wrapped chapters">
            {cards.map((card, i) => (
              <button
                key={card.id}
                aria-current={page === i ? "step" : undefined}
                onClick={() => setPosition(i)}
              >
                <i className={page === i ? "current" : ""} />
                {chapters[card.id]}
              </button>
            ))}
          </nav>
          <div
            className="wrapped-slide"
            onTouchStart={(event) => {
              const t = event.touches[0];
              touch.current = t ? { x: t.clientX, y: t.clientY } : null;
            }}
            onTouchCancel={() => {
              touch.current = null;
            }}
            onTouchEnd={(event) => {
              const start = touch.current,
                t = event.changedTouches[0];
              touch.current = null;
              if (
                start &&
                t &&
                Math.abs(start.x - t.clientX) > 50 &&
                Math.abs(start.x - t.clientX) >
                  Math.abs(start.y - t.clientY) * 1.5
              )
                go(start.x > t.clientX ? 1 : -1);
            }}
          >
            {guessing ? (
              <section className="wrapped-quiz" aria-label="Step record quiz">
                <svg
                  viewBox="0 0 360 110"
                  preserveAspectRatio="xMaxYMin meet"
                  aria-hidden="true"
                >
                  <WrappedGrooves chapter="steps" color={selected.color} />
                </svg>
                <span>zoop wrapped</span>
                <h2>Which day took you furthest?</h2>
                <p>Your step record was on one of these days.</p>
                <div className="wrapped-dates">
                  {dates.map((date) => (
                    <button key={date} onClick={() => setPicked(date)}>
                      {dateLabel(date)}
                    </button>
                  ))}
                </div>
              </section>
            ) : (
              <>
                <WrappedCard
                  key={selected.id}
                  svgRef={svg}
                  story={selected}
                  year={recap.year}
                  feedback={selected.id === "steps" ? feedback : ""}
                />
                <WrappedReadings story={selected} year={recap.year} />
              </>
            )}
            <div className="wrapped-controls">
              <button
                aria-label="Previous card"
                disabled={page === 0}
                onClick={() => go(-1)}
              >
                <ChevronLeft size={19} />
              </button>
              {guessing ? (
                <button onClick={() => setPicked("skip")}>Show record</button>
              ) : (
                <ShareCard
                  key={`${recap.year}-${selected.id}`}
                  svg={svg}
                  filename={`zoop-wrapped-${recap.year}-${selected.id}.png`}
                />
              )}
              <button
                aria-label={last ? "Replay Wrapped" : "Next card"}
                onClick={last ? replay : () => go(1)}
              >
                {last ? <RotateCcw size={19} /> : <ChevronRight size={19} />}
              </button>
            </div>
          </div>
          <span role="status" className="sr-only">
            Card {page + 1} of {cards.length}.{" "}
            {guessing
              ? "Which day took you furthest?"
              : [
                  selected.id === "steps" ? feedback : "",
                  selected.heading.join(" "),
                  selected.value,
                  selected.detail,
                ]
                  .filter(Boolean)
                  .join(". ")}
          </span>
        </>
      )}
    </dialog>
  );
}

function ShareCard({
  svg,
  filename,
}: {
  svg: RefObject<SVGSVGElement | null>;
  filename: string;
}) {
  const [file, setFile] = useState<File | null>(null);
  const [url, setUrl] = useState("");
  const [error, setError] = useState(false);
  const [retry, setRetry] = useState(0);
  const [sharing, setSharing] = useState(false);
  useEffect(() => {
    const node = svg.current;
    if (!node) return;
    let active = true,
      href = "";
    setError(false);
    setFile(null);
    setUrl("");
    cardImage(node)
      .then((blob) => {
        if (!active) return;
        href = URL.createObjectURL(blob);
        setUrl(href);
        setFile(new File([blob], filename, { type: "image/png" }));
      })
      .catch(() => {
        if (active) setError(true);
      });
    return () => {
      active = false;
      if (href) URL.revokeObjectURL(href);
    };
  }, [svg, filename, retry]);
  const canShare = !!file && navigator.canShare?.({ files: [file] });
  async function share() {
    if (!file || sharing) return;
    setSharing(true);
    try {
      await navigator.share({ files: [file] });
    } catch (e) {
      if (!(e instanceof DOMException && e.name === "AbortError"))
        setError(true);
    } finally {
      setSharing(false);
    }
  }
  return canShare && !error ? (
    <button onClick={share} disabled={sharing}>
      <Share2 size={16} />
      {sharing ? "Sharing…" : "Share card"}
    </button>
  ) : url ? (
    <a download={filename} href={url}>
      <Download size={16} />
      Download card
    </a>
  ) : error ? (
    <button onClick={() => setRetry((n) => n + 1)}>Retry image</button>
  ) : (
    <button disabled>Preparing image…</button>
  );
}
