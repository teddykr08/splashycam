"use client";

import { useEffect, useRef, useState } from "react";

type ScopeMode = "top" | "side";

/** The buy page's tour, in the viewer's own order (VIEWS in public/360/splashycam_scope.html). */
const TOUR = ["side scope", "side scope, on a gun", "top scope", "top scope, on a gun", "top scope, leg off", "leg off, on a gun"] as const;

/**
 * A 360 viewer from public/360/ in an iframe. The still frame (or a soft
 * placeholder) shows first; the iframe only mounts once the box is near the
 * screen, the page has finished loading, and the visitor has interacted (or a
 * few seconds have passed), so it never slows the first paint.
 * The hero's auto-spin ignores touches (pointer-events: none in CSS) so a
 * thumb on it scrolls the page on iPhone instead of getting stuck in the iframe.
 */
export function Spin360({
  src,
  poster,
  title,
  drag = false,
  priority = false,
  modes = false,
  tour = false,
}: {
  src: string;
  poster: string | null;
  title: string;
  /** The buy page's drag-to-rotate viewer (takes touches). */
  drag?: boolean;
  /** Above the fold: fetch the still frame early (it's the LCP image). */
  priority?: boolean;
  /** The hero: a "top scope / side scope" switch under the viewer (starts on top). */
  modes?: boolean;
  /** The buy page: fades through every way to wear it. Tap for the next one, drag to spin. */
  tour?: boolean;
}) {
  const box = useRef<HTMLDivElement>(null);
  const frame = useRef<HTMLIFrameElement>(null);
  const [mounted, setMounted] = useState(false);
  const [ready, setReady] = useState(false);
  const [mode, setMode] = useState<ScopeMode>("top");
  const [view, setView] = useState(0);

  // Tell the viewer which way the phone is mounted (also right after it loads).
  useEffect(() => {
    if (modes && ready) frame.current?.contentWindow?.postMessage(`sc360:${mode}`, window.location.origin);
  }, [modes, ready, mode]);

  // The viewer changes views by itself too, and says so (see onMessage).
  const go = (next: number) => {
    const n = (next + TOUR.length) % TOUR.length;
    frame.current?.contentWindow?.postMessage(`sc360:view:${n}`, window.location.origin);
  };

  const choose = (next: ScopeMode) => {
    setMode(next);
    setMounted(true);
  };

  useEffect(() => {
    const el = box.current;
    if (!el) return;
    let cancelled = false;
    let timer = 0;
    const EVENTS = ["scroll", "pointerdown", "touchstart", "keydown", "mousemove"] as const;
    const stop = () => {
      window.clearTimeout(timer);
      for (const ev of EVENTS) window.removeEventListener(ev, start);
    };
    // The viewer is ~1 MB of WebGL: start it on the first sign of a person
    // (scroll, touch, mouse, key) or a few seconds after the page has loaded,
    // so it never competes with the first paint for bandwidth or CPU.
    const start = () => {
      stop();
      if (!cancelled) setMounted(true);
    };
    const afterLoad = () => {
      for (const ev of EVENTS) window.addEventListener(ev, start, { once: true, passive: true });
      timer = window.setTimeout(start, 2500);
    };
    const io = new IntersectionObserver(
      (entries) => {
        if (!entries.some((e) => e.isIntersecting)) return;
        io.disconnect();
        if (document.readyState === "complete") afterLoad();
        else window.addEventListener("load", afterLoad, { once: true });
      },
      { rootMargin: "200px" },
    );
    io.observe(el);
    return () => {
      cancelled = true;
      stop();
      io.disconnect();
      window.removeEventListener("load", afterLoad);
    };
  }, []);

  // The viewer posts "sc360:ready" after its first frame (?embed mode, see
  // public/360/). Until then, or for good if WebGL fails, the still frame stays.
  useEffect(() => {
    const onMessage = (e: MessageEvent) => {
      if (e.origin !== window.location.origin || e.source !== frame.current?.contentWindow || typeof e.data !== "string") return;
      if (e.data === "sc360:ready") setReady(true);
      else if (e.data.startsWith("sc360:view:")) setView(Number(e.data.slice("sc360:view:".length)));
    };
    window.addEventListener("message", onMessage);
    return () => window.removeEventListener("message", onMessage);
  }, []);

  const viewer = (
    <div ref={box} className={`sc-spin${drag ? " sc-spin--drag" : ""}`} data-ready={ready || undefined}>
      {poster ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img
          src={poster}
          alt={title}
          className="sc-spin__poster"
          decoding="async"
          fetchPriority={priority ? "high" : "auto"}
          loading={priority ? "eager" : "lazy"}
        />
      ) : (
        <div className="sc-spin__poster sc-spin__shimmer" aria-hidden="true" />
      )}
      {mounted && (
        <iframe
          ref={frame}
          src={`${src}?embed=1${tour ? "&views=1" : ""}`}
          title={title}
          className="sc-spin__frame"
          tabIndex={drag ? undefined : -1}
          referrerPolicy="same-origin"
        />
      )}
      {drag && (
        <p className="sc-spin__hint" aria-hidden="true">
          {tour ? "tap or drag" : "drag to spin"}
        </p>
      )}
    </div>
  );

  if (tour) {
    return (
      <div className="sc-scope">
        {viewer}
        <div className="sc-tour" role="group" aria-label="Ways to mount it">
          <button type="button" className="sc-tour__arrow" aria-label="Previous view" disabled={!ready} onClick={() => go(view - 1)}>
            ‹
          </button>
          <div className="sc-tour__middle">
            <p className="sc-tour__label">{TOUR[view]}</p>
            <div className="sc-tour__dots" aria-hidden="true">
              {TOUR.map((label, i) => (
                <span key={label} data-on={i === view || undefined} />
              ))}
            </div>
          </div>
          <button type="button" className="sc-tour__arrow" aria-label="Next view" disabled={!ready} onClick={() => go(view + 1)}>
            ›
          </button>
        </div>
      </div>
    );
  }
  if (!modes) return viewer;
  return (
    <div className="sc-scope">
      {viewer}
      <div className="sc-scope__switch" role="group" aria-label="Where the phone goes">
        {(["top", "side"] as const).map((m) => (
          <button key={m} type="button" aria-pressed={mode === m} onClick={() => choose(m)}>
            {m} scope
          </button>
        ))}
      </div>
    </div>
  );
}
