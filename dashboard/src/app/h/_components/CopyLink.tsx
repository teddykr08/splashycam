"use client";

import { useState } from "react";

/** A link (or code) with a big copy button. Falls back to selecting the text. */
export function CopyLink({
  url,
  id = "share-link",
  label = "Your share link",
  button = "Copy link",
}: {
  url: string;
  id?: string;
  label?: string;
  button?: string;
}) {
  const [copied, setCopied] = useState(false);

  async function copy() {
    try {
      await navigator.clipboard.writeText(url);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      const input = document.getElementById(id) as HTMLInputElement | null;
      input?.select();
    }
  }

  return (
    <div className="sc-copy">
      <label className="sr-only" htmlFor={id}>
        {label}
      </label>
      <input id={id} className="sc-field sc-copy__url" value={url} readOnly onFocus={(e) => e.currentTarget.select()} />
      <button type="button" className="sc-btn sc-btn--wide" onClick={copy}>
        {copied ? "Copied!" : button}
      </button>
      <p className="sr-only" aria-live="polite">
        {copied ? "Copied" : ""}
      </p>
    </div>
  );
}
