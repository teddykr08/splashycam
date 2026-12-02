"use client";

import { useActionState } from "react";
import { addRep, type AddRepState } from "./actions";

/** Add a rep: name, school, vanity slug, discount code. */
export function AddRepForm() {
  const [state, action, pending] = useActionState(addRep, { status: "idle" } as AddRepState);

  return (
    <form action={action} className="sc-admin__form sc-admin__addrep">
      <input className="sc-field" name="name" placeholder="Name" aria-label="Name" required maxLength={100} />
      <input className="sc-field" name="school" placeholder="School" aria-label="School" required maxLength={120} />
      <input
        className="sc-field"
        name="slug"
        placeholder="slug (ontario)"
        aria-label="Slug"
        required
        pattern="[A-Za-z0-9\-]{2,40}"
        autoCapitalize="off"
        spellCheck={false}
      />
      <input className="sc-field" name="code" placeholder="CODE" aria-label="Discount code" required pattern="[A-Za-z0-9_\-]{2,30}" autoCapitalize="characters" spellCheck={false} />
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
