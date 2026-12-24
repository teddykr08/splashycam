"use client";

import { useEffect, useRef, useState } from "react";

/**
 * The scope mini-game (public/play/, an iframe). It's ~1 MB of WebGL, so
 * nothing downloads until someone taps play: until then it's a still frame.
 */
export function ScopeGame({ src, poster }: { src: string; poster: string }) {
  const frame = useRef<HTMLIFrameElement>(null);
  const [playing, setPlaying] = useState(false);

  // "get a splashy cam" on the score card: follow this page's own Buy now, so
  // a rep's code stays attached. Sold out or closed: go to the form instead.
  useEffect(() => {
    const onMessage = (e: MessageEvent) => {
      if (e.origin !== window.location.origin || e.source !== frame.current?.contentWindow || e.data !== "sc-game:buy") return;
      const buy = document.querySelector<HTMLAnchorElement>("#buy-top a");
      if (buy) buy.click();
      else document.getElementById("get-yours")?.scrollIntoView({ behavior: "smooth" });
    };
    window.addEventListener("message", onMessage);
    return () => window.removeEventListener("message", onMessage);
  }, []);

  return (
    <div className="sc-game">
      {playing ? (
        <iframe ref={frame} src={`${src}?embed=1`} title="Splashy Cam scope game" className="sc-game__frame" referrerPolicy="same-origin" />
      ) : (
        <button type="button" className="sc-game__start" onClick={() => setPlaying(true)}>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={poster} alt="" loading="lazy" decoding="async" />
          <span className="sc-btn sc-game__play">play</span>
        </button>
      )}
    </div>
  );
}
