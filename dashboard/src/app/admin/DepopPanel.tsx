"use client";

import { useActionState } from "react";
import { logDepopSale, setDepopLink, type DepopFormState } from "./actions";

const initial: DepopFormState = { ok: false, message: null };

export function DepopLinkForm({ link }: { link: string | null }) {
  const [state, action, pending] = useActionState(setDepopLink, initial);
  return (
    <form action={action} className="sc-admin__inlineform">
      <input className="sc-field" name="link" defaultValue={link ?? ""} placeholder="paste your Depop listing link" aria-label="Depop listing link" autoCapitalize="off" autoComplete="off" spellCheck={false} />
      <button className="sc-btn sc-admin__pay" type="submit" disabled={pending}>
        save link
      </button>
      {state.message && <p className="sc-admin__line" role="status">{state.message}</p>}
    </form>
  );
}

export function DepopSaleForm({ reps }: { reps: { id: string; code: string }[] }) {
  const [state, action, pending] = useActionState(logDepopSale, initial);
  return (
    <form action={action} className="sc-admin__inlineform">
      <input className="sc-field" name="buyer" placeholder="their Depop username" aria-label="Depop username" required maxLength={60} autoCapitalize="off" autoComplete="off" spellCheck={false} />
      <select className="sc-field" name="host" aria-label="Rep" defaultValue="">
        <option value="">no rep code</option>
        {reps.map((r) => (
          <option key={r.id} value={r.id}>
            {r.code}
          </option>
        ))}
      </select>
      <input className="sc-field" name="units" type="number" min={1} max={50} defaultValue={1} aria-label="How many" required />
      <input className="sc-field" name="price" placeholder="sold for (9.99)" aria-label="Sold for" inputMode="decimal" autoComplete="off" />
      <button className="sc-btn sc-admin__pay" type="submit" disabled={pending}>
        {pending ? "saving…" : "log sale"}
      </button>
      {state.message && <p className="sc-admin__line" role="status">{state.message}</p>}
    </form>
  );
}
