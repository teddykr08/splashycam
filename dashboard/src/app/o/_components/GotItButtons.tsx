"use client";

import { useActionState } from "react";
import type { BuyerResponse } from "@/lib/rules";
import type { GotItState } from "../actions";

const initial: GotItState = { status: "idle" };

/** "got it?" yes / no. Shows their current answer and lets them change it. */
export function GotItButtons({
  current,
  action,
}: {
  current: BuyerResponse;
  action: (prev: GotItState, fd: FormData) => Promise<GotItState>;
}) {
  const [state, formAction, pending] = useActionState(action, initial);

  if (current === "yes") return <p className="sc-text">you said you got it. have fun out there.</p>;

  return (
    <form action={formAction} className="sc-gotit">
      <div className="sc-gotit__buttons">
        <button
          className="sc-btn sc-gotit__btn"
          type="submit"
          name="answer"
          value="yes"
          disabled={pending}
        >
          yes, got it
        </button>
        <button
          className={`sc-btn sc-btn--sky sc-gotit__btn${current === "no" ? " sc-gotit__btn--on" : ""}`}
          type="submit"
          name="answer"
          value="no"
          disabled={pending}
          aria-pressed={current === "no"}
        >
          no, something&apos;s wrong
        </button>
      </div>
      <p className="sc-hint" role="status">
        {state.status === "error"
          ? state.message
          : current === "no"
              ? "ok, we'll look into it. DM us what happened. if you get it later, change this to yes."
              : ""}
      </p>
    </form>
  );
}
