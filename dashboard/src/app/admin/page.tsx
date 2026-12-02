import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { connection } from "next/server";
import { Suspense } from "react";
import { AddRepForm } from "./AddRepForm";
import { logout, markPaid, setCode, setSlug } from "./actions";
import { isAdmin } from "@/lib/admin-auth";
import { hostCodesLive } from "@/lib/flags";
import { loadRepRows, type RepRow } from "@/lib/reps";
import { priceText } from "@/lib/store";
import { createAdminClient } from "@/lib/supabase/admin";

export const metadata: Metadata = { title: "Admin · Splashy Cam", robots: { index: false, follow: false } };

// One job: reps. Add one at the top; one row each below with their link, code,
// visits, orders, units, what they're owed and what's been paid.
export default function AdminPage() {
  return (
    <main className="sc-admin">
      <Suspense fallback={<p className="sc-text">Loading…</p>}>
        <Admin />
      </Suspense>
    </main>
  );
}

async function Admin() {
  if (!(await isAdmin())) redirect("/admin/login");
  await connection(); // always fresh
  const rows = await loadRepRows(createAdminClient());
  return (
    <div className="sc-admin__wrap">
      <div className="sc-admin__top">
        <h1 className="sc-admin__title">Reps</h1>
        <form action={logout}>
          <button className="sc-admin__link" type="submit">
            log out
          </button>
        </form>
      </div>
      <AddRepForm />
      <RepTable rows={rows} codesLive={hostCodesLive()} />
    </div>
  );
}

function RepTable({ rows, codesLive }: { rows: RepRow[]; codesLive: boolean }) {
  if (!rows.length) return <p className="sc-text">No reps yet.</p>;

  return (
    <div className="sc-admin__table">
      <table>
        <thead>
          <tr>
            <th>Name</th>
            <th>School</th>
            <th>Slug</th>
            <th>Shopify code</th>
            <th>Link visits</th>
            <th>Orders via link</th>
            <th>Orders via code only</th>
            <th>Units</th>
            <th>Owed</th>
            <th>Paid</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id}>
              <td>{r.name}</td>
              <td>{r.school}</td>
              <td>
                <form action={setSlug.bind(null, r.id)} className="sc-admin__cell">
                  <input className="sc-field" name="slug" defaultValue={r.slug ?? ""} aria-label={`Slug for ${r.name}`} required />
                  <button className="sc-admin__link" type="submit">
                    save
                  </button>
                </form>
                {r.slug && <span className="sc-admin__small">splashycam.shop/{r.slug}</span>}
              </td>
              <td>
                <form action={setCode.bind(null, r.id)} className="sc-admin__cell">
                  <input className="sc-field" name="code" defaultValue={r.discount_code ?? ""} aria-label={`Code for ${r.name}`} required />
                  <button className="sc-admin__link" type="submit">
                    save
                  </button>
                </form>
                {codesLive && r.discount_code && !r.shopify_discount_id && (
                  <span className="sc-admin__small sc-error">not in Shopify yet (save to retry)</span>
                )}
              </td>
              <td>{r.link_visits}</td>
              <td>{r.viaLink}</td>
              <td>{r.viaCodeOnly}</td>
              <td>{r.units}</td>
              <td>{priceText(r.owedCents)}</td>
              <td>{priceText(r.paidCents)}</td>
              <td>
                {r.dueCents > 0 ? (
                  <form action={markPaid.bind(null, r.id)}>
                    <button className="sc-btn sc-admin__pay" type="submit">
                      mark {priceText(r.dueCents)} paid
                    </button>
                  </form>
                ) : (
                  <span className="sc-admin__small">paid up</span>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
