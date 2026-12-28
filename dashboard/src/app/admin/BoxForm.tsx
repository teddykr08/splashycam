"use client";

import { useActionState } from "react";
import { turnBoxOff, turnBoxOn, type BoxFormState } from "./actions";

const initial: BoxFormState = { message: null };

/** One rep's School box: turn it on with a school and game date, change those, or turn it off. */
export function BoxForm({ hostId, on, school, gameDate }: { hostId: string; on: boolean; school: string | null; gameDate: string | null }) {
  const [state, action, pending] = useActionState(turnBoxOn.bind(null, hostId), initial);
  return (
    <>
      <form action={action} className="sc-admin__cell">
        <input className="sc-field" name="school" defaultValue={school ?? ""} aria-label="School" placeholder="school" required maxLength={120} />
        <input className="sc-field" name="game" type="date" defaultValue={gameDate ?? ""} aria-label="Game starts" required />
        <button className="sc-admin__link" type="submit" disabled={pending}>
          {on ? "save" : "turn on"}
        </button>
      </form>
      {on && (
        <form action={turnBoxOff.bind(null, hostId)}>
          <button className="sc-admin__link" type="submit">
            turn off
          </button>
        </form>
      )}
      {state.message && (
        <span className="sc-admin__small sc-error" role="alert">
          {state.message}
        </span>
      )}
    </>
  );
}
