"use client";

import { useEffect, useRef, type ReactNode } from "react";

/**
 * Children marked data-reveal fade/slide in as they scroll into view. The
 * server HTML shows everything (no JS, no flash); after hydration only the
 * blocks still below the fold get hidden and then revealed. Off for
 * prefers-reduced-motion.
 */
export function Reveal({ children, className }: { children: ReactNode; className?: string }) {
  const root = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const el = root.current;
    if (!el || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const below = Array.from(el.querySelectorAll<HTMLElement>("[data-reveal]")).filter(
      (b) => b.getBoundingClientRect().top > window.innerHeight,
    );
    for (const b of below) b.dataset.reveal = "hidden";
    // A scroll check rather than an IntersectionObserver: a fast flick can jump a
    // block from below the screen to above it without it ever "intersecting".
    let pending = below;
    let frame = 0;
    const check = () => {
      frame = 0;
      const line = window.innerHeight * 0.92;
      pending = pending.filter((b) => {
        if (b.getBoundingClientRect().top > line) return true;
        b.dataset.reveal = "shown";
        return false;
      });
      if (!pending.length) window.removeEventListener("scroll", onScroll);
    };
    const onScroll = () => {
      frame ||= window.requestAnimationFrame(check);
    };
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => {
      window.removeEventListener("scroll", onScroll);
      window.cancelAnimationFrame(frame);
    };
  }, []);

  return (
    <div ref={root} className={className}>
      {children}
    </div>
  );
}
