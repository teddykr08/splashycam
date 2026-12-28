"use client";

import { useActionState } from "react";
import type { BoxAcceptState } from "../actions";

const initial: BoxAcceptState = { message: null };
const FIELDS = [
  { name: "name", label: "Name on the package", auto: "name" },
  { name: "address1", label: "Street address", auto: "address-line1" },
  { name: "address2", label: "Apt, unit (optional)", auto: "address-line2" },
  { name: "city", label: "City", auto: "address-level2" },
  { name: "state", label: "State (CA)", auto: "address-level1" },
  { name: "zip", label: "ZIP", auto: "postal-code" },
];

/** The rep says yes to a school box and where to send it. Buyers can't see the box until they do. */
export function BoxAccept({ action }: { action: (prev: BoxAcceptState, fd: FormData) => Promise<BoxAcceptState> }) {
  const [state, submit, pending] = useActionState(action, initial);
  return (
    <form action={submit} className="sc-boxform">
      {FIELDS.map((f) => (
        <div key={f.name} className="sc-field-group">
          <label className="sc-label" htmlFor={`box-${f.name}`}>
            {f.label}
          </label>
          <input
            id={`box-${f.name}`}
            name={f.name}
            className="sc-field"
            autoComplete={f.auto}
            defaultValue={state.values?.[f.name]}
            maxLength={f.name === "state" ? 2 : 120}
            required={f.name !== "address2"}
          />
        </div>
      ))}
      {state.message && (
        <p className="sc-error" role="alert">
          {state.message}
        </p>
      )}
      <button className="sc-btn sc-btn--wide" type="submit" disabled={pending}>
        {pending ? "One sec…" : "I'm in, open my box"}
      </button>
      <p className="sc-hint">Only we see your address, and only to ship your box.</p>
    </form>
  );
}
