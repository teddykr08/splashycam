"use client";

import { useActionState } from "react";
import type { GotItState } from "../actions";

const initial: GotItState = { status: "idle" };

/** Did you get it? Starts on yes; they can switch it either way, any time. */
export function GotItButtons({ current, action }: { current: "yes" | "no"; action: (prev: GotItState, fd: FormData) => Promise<GotItState> }) {
  const [state, formAction, pending] = useActionState(action, initial);
  return (
    <form action={formAction} className="sc-gotit">
      <div className="sc-gotit__buttons">
        {(["yes", "no"] as const).map((answer) => (
          <button
            key={answer}
            className={`sc-btn sc-gotit__btn${current === answer ? "" : " sc-gotit__btn--off"}`}
            type="submit"
            name="answer"
            value={answer}
            disabled={pending}
            aria-pressed={current === answer}
          >
            {current === answer && "✓ "}
            {answer === "yes" ? "yes" : "no, i didn't"}
          </button>
        ))}
      </div>
      <p className="sc-hint" role="status">
        {state.status === "error"
          ? state.message
          : current === "no"
            ? "ok, it's marked as not received. we'll look into it. if it shows up, switch it back to yes."
            : "nothing to do if you got it. if you didn't, tap no."}
      </p>
    </form>
  );
}
