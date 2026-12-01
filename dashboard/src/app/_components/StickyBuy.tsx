"use client";

import Link from "next/link";
import { useEffect, useState } from "react";

/**
 * Phones only (CSS): a buy bar pinned to the bottom of the screen once the top
 * "Buy now" (#buy-top) has scrolled away, hidden again when the bottom one
 * (#buy-bottom) is on screen or scrolled past, so there's never two at once.
 */
export function StickyBuy({ href, price }: { href: string; price: string }) {
  const [show, setShow] = useState(false);

  useEffect(() => {
    const top = document.getElementById("buy-top");
    const bottom = document.getElementById("buy-bottom");
    if (!top) return;
    let topGone = false;
    let bottomReached = false;
    const io = new IntersectionObserver((entries) => {
      for (const e of entries) {
        const above = e.boundingClientRect.top < 0;
        if (e.target === top) topGone = !e.isIntersecting && above;
        else bottomReached = e.isIntersecting || above;
      }
      setShow(topGone && !bottomReached);
    });
    io.observe(top);
    if (bottom) io.observe(bottom);
    return () => io.disconnect();
  }, []);

  return (
    <div className="sc-sticky" data-show={show || undefined} inert={!show}>
      <span className="sc-sticky__price">{price}</span>
      <Link href={href} className="sc-btn sc-buynow sc-sticky__btn">
        Buy now
      </Link>
    </div>
  );
}
