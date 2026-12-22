"use client";

import { useActionState } from "react";
import { signUpAsRep, type RepSignupState } from "../actions";
import { CopyLink } from "../h/_components/CopyLink";
import { Field, inputProps } from "./Field";
import { Honeypot } from "./Honeypot";

const SITE = "https://www.splashycam.shop";
const initial: RepSignupState = { status: "idle" };

/** /hosts: pick a code (+ optional Instagram) and you're a rep right away. */
export function RepSignup() {
  const [state, action, pending] = useActionState(signUpAsRep, initial);

  if (state.status === "done") return <YoureIn code={state.code} slug={state.slug} token={state.token} />;

  const error = state.status === "error" ? state : null;
  const errors = error?.field ? { [error.field]: error.message } : {};
  const values = error?.values ?? {};

  return (
    <form action={action} className="sc-host-form">
      <h2 className="sc-hosts__formtitle">pick your code</h2>
      <Honeypot />
      <Field id="code" label="Your code" error={errors.code}>
        <input
          {...inputProps("code", errors, values)}
          placeholder="ONTARIO"
          required
          minLength={2}
          maxLength={30}
          pattern="[A-Za-z0-9_\-]{2,30}"
          title="2-30 letters or numbers (- and _ are ok too)"
          autoCapitalize="characters"
          autoComplete="off"
          spellCheck={false}
          style={{ textTransform: "uppercase" }}
        />
      </Field>
      <p className="sc-hint">Your people type it at checkout. It&apos;s also your link: splashycam.shop/yourcode.</p>
      <Field id="instagram" label="Instagram username (optional)" error={errors.instagram}>
        <input {...inputProps("instagram", errors, values)} placeholder="@yourhandle" autoCapitalize="off" autoComplete="off" spellCheck={false} />
      </Field>

      {error && !error.field && (
        <p className="sc-error" role="alert">
          {error.message}
        </p>
      )}
      <button className="sc-btn sc-btn--wide" type="submit" disabled={pending}>
        {pending ? "Setting you up…" : "Make me a rep"}
      </button>
    </form>
  );
}

function YoureIn({ code, slug, token }: { code: string; slug: string; token: string }) {
  const link = `${SITE}/${slug}`;
  const dashboard = `${SITE}/h/${token}`;
  return (
    <div className="sc-host-form sc-repdone" role="status">
      <p className="sc-done">you&apos;re a rep 🎉</p>
      <p className="sc-repdone__deal">12.5% off for your people, 12.5% for you on every one.</p>

      <section className="sc-repdone__block" aria-labelledby="rep-code">
        <h2 className="sc-hostdash__h" id="rep-code">
          your code
        </h2>
        <p className="sc-repdone__code">{code}</p>
      </section>

      <section className="sc-repdone__block" aria-labelledby="rep-link">
        <h2 className="sc-hostdash__h" id="rep-link">
          your link
        </h2>
        <CopyLink url={link} id="rep-link-url" label="Your link" />
      </section>

      <a className="sc-btn sc-btn--wide" href={`/h/${token}/story`} download={`splashy-cam-${slug}.png`}>
        Download your story graphic
      </a>

      <section className="sc-repdone__block" aria-labelledby="rep-dash">
        <h2 className="sc-hostdash__h" id="rep-dash">
          your dashboard
        </h2>
        <p className="sc-hint">Track your sales and what you&apos;ve earned. Bookmark it: it&apos;s the only way back in.</p>
        <CopyLink url={dashboard} id="rep-dash-url" label="Your dashboard link" />
        <a className="sc-repdone__open" href={`/h/${token}`}>
          open my dashboard →
        </a>
      </section>
    </div>
  );
}
