import {
  CalendarDays,
  ChevronLeft,
  ChevronRight,
  Download,
  Share2,
  X,
} from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { endpoint } from "./data";
import { useRead } from "./hooks";
import { LoadingBar } from "./Loading";
import { WrappedCard, WrappedReadings, cardImage } from "./WrappedCard";
import { stories, type Story, type WrappedRecap } from "./wrappedCards";
import "./wrapped.css";

export function WrappedEntry({ device }: { device: string }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <button className="wrapped-entry" onClick={() => setOpen(true)}>
        <CalendarDays size={18} />
        <span>Zoop Wrapped</span>
        <ChevronRight size={16} />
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
  const touch = useRef<{ x: number; y: number } | null>(null);
  const request = useRead<WrappedRecap>(
    endpoint(device, `wrapped/${year ?? "current"}`),
    retry,
  );
  const recap = request.data;
  const cards = recap ? stories(recap) : [];
  const page = Math.min(position, Math.max(0, cards.length - 1));
  const selected = cards[page];
  const shownYear = year ?? recap?.year;
  const go = (delta: number) =>
    setPosition(Math.max(0, Math.min(cards.length - 1, page + delta)));
  function changeYear(delta: number) {
    if (shownYear === undefined) return;
    setPosition(0);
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
          <div className="wrapped-progress" aria-hidden="true">
            {cards.map((card, i) => (
              <i key={card.id} className={page === i ? "current" : ""} />
            ))}
          </div>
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
            <StorySlide
              key={`${recap.year}-${selected.id}`}
              story={selected}
              year={recap.year}
              previous={() => go(-1)}
              next={() => go(1)}
              first={page === 0}
              last={page === cards.length - 1}
            />
          </div>
          <span role="status" className="sr-only">
            Card {page + 1} of {cards.length}. {selected.heading.join(" ")}.{" "}
            {selected.value}. {selected.detail}.
          </span>
        </>
      )}
    </dialog>
  );
}

function StorySlide({
  story,
  year,
  previous,
  next,
  first,
  last,
}: {
  story: Story;
  year: number;
  previous: () => void;
  next: () => void;
  first: boolean;
  last: boolean;
}) {
  const svg = useRef<SVGSVGElement>(null);
  const [file, setFile] = useState<File | null>(null);
  const [url, setUrl] = useState("");
  const [error, setError] = useState(false);
  const [retry, setRetry] = useState(0);
  const [sharing, setSharing] = useState(false);
  const filename = `zoop-wrapped-${year}-${story.id}.png`;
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
  }, [filename, retry]);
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
  return (
    <>
      <WrappedCard svgRef={svg} story={story} year={year} />
      <WrappedReadings story={story} year={year} />
      <div className="wrapped-controls">
        <button aria-label="Previous card" disabled={first} onClick={previous}>
          <ChevronLeft size={19} />
        </button>
        {canShare && !error ? (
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
        )}
        <button aria-label="Next card" disabled={last} onClick={next}>
          <ChevronRight size={19} />
        </button>
      </div>
    </>
  );
}
