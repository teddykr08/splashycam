"use client";

import { useActionState } from "react";
import { addRep, type AddRepState } from "./actions";

/** Add a rep: their code (the slug is made from it) and, optionally, their Instagram. */
export function AddRepForm() {
  const [state, action, pending] = useActionState(addRep, { status: "idle" } as AddRepState);

  return (
    <form action={action} className="sc-admin__form sc-admin__addrep">
      <input
        className="sc-field"
        name="code"
        placeholder="Code (ONTARIO)"
        aria-label="Code"
        required
        pattern="[A-Za-z0-9_\-]{2,30}"
        autoCapitalize="characters"
        autoComplete="off"
        spellCheck={false}
      />
      <input
        className="sc-field"
        name="instagram"
        placeholder="Instagram username (optional)"
        aria-label="Instagram username (optional)"
        autoCapitalize="off"
        autoComplete="off"
        spellCheck={false}
      />
      <button className="sc-btn" type="submit" disabled={pending}>
        {pending ? "Adding…" : "Add rep"}
      </button>
      {state.status !== "idle" && (
        <p className={state.status === "error" ? "sc-error sc-admin__msg" : "sc-admin__msg"} role="status">
          {state.message}
        </p>
      )}
    </form>
  );
}
