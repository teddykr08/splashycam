"use client";

import { useState } from "react";
import { DEPOP_PRICE_CENTS } from "@/lib/rules";
import { priceText } from "@/lib/store";

/**
 * The main way to buy: our Depop listing. Depop has no rep codes, so with a rep
 * the button also copies "code: malibu" for them to send us in a Depop message.
 */
export function DepopOption({ hostCode, code }: { hostCode: string | null; code: string | null }) {
  const [copied, setCopied] = useState(false);
  const message = code ? `code: ${code.toLowerCase()}` : null;
  const price = priceText(DEPOP_PRICE_CENTS);
  return (
    <div className="sc-card sc-order-form sc-depop">
      <div className="sc-delivery__only sc-delivery__only--priced">
        On Depop (cheapest)
        <span className="sc-delivery__price">{price}</span>
      </div>
      <a
        className="sc-btn sc-btn--wide sc-buynow sc-buynow--checkout"
        href={hostCode ? `/depop?host=${encodeURIComponent(hostCode)}` : "/depop"}
        target="_blank"
        rel="noopener"
        onClick={() => {
          if (message) navigator.clipboard?.writeText(message).then(() => setCopied(true), () => {});
        }}
      >
        Get it on Depop
      </a>
      {message && (
        <p className="sc-codeline" aria-live="polite">
          message us <strong>{message}</strong> on Depop after you buy, so your rep gets credit{copied && " · copied ✓"}
        </p>
      )}
      <p className="sc-drop">Depop adds its own fee and tax at checkout. about $12 total.</p>
    </div>
  );
}
