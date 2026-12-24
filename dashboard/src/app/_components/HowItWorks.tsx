"use client";

import { useState } from "react";

/**
 * "how does an off-center camera work as a scope?" A big question that opens an
 * animation (public/play/how-it-works.html, an iframe). Nothing downloads until
 * it's tapped.
 */
export function HowItWorks({ src }: { src: string }) {
  const [open, setOpen] = useState(false);
  return (
    <div className="sc-how">
      <h2 className="sc-how__title">
        <button type="button" className="sc-how__ask" aria-expanded={open} onClick={() => setOpen(!open)}>
          <span className="sc-how__mark" aria-hidden="true">
            {open ? "×" : "?"}
          </span>
          how does an off-center camera work as a scope?
        </button>
      </h2>
      {open && <iframe src={`${src}?embed=1`} title="How the scope works, animation" className="sc-how__frame" referrerPolicy="same-origin" />}
    </div>
  );
}
