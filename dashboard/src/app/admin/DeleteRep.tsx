"use client";

import { useActionState } from "react";
import { removeRep, type DeleteRepState } from "./actions";

/** Delete a rep after a confirm. Reps with orders or payouts are refused (the message says so). */
export function DeleteRep({ hostId, code }: { hostId: string; code: string | null }) {
  const [state, action, pending] = useActionState(() => removeRep(hostId), { message: null } as DeleteRepState);
  return (
    <form
      action={action}
      onSubmit={(e) => {
        if (!confirm(`Delete ${code ?? "this rep"}? Their link and dashboard stop working.`)) e.preventDefault();
      }}
    >
      <button className="sc-admin__link sc-admin__delete" type="submit" disabled={pending}>
        {pending ? "deleting…" : "delete"}
      </button>
      {state.message && <span className="sc-admin__small sc-error">{state.message}</span>}
    </form>
  );
}
