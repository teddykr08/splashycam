"use client";

import { useEffect, useRef, useState } from "react";

/** The launch clip further down the page: no download until it's nearly on screen. */
export function LazyClip({ src }: { src: string }) {
  const ref = useRef<HTMLVideoElement>(null);
  const [near, setNear] = useState(false);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const io = new IntersectionObserver(
      (entries) => {
        if (!entries.some((e) => e.isIntersecting)) return;
        io.disconnect();
        setNear(true);
      },
      { rootMargin: "300px" },
    );
    io.observe(el);
    return () => io.disconnect();
  }, []);

  return (
    <div className="sc-card sc-clip">
      <video ref={ref} src={near ? src : undefined} autoPlay loop muted playsInline preload="none" aria-label="Splashy Cam in action" />
    </div>
  );
}
