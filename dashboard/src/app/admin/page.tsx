import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { connection } from "next/server";
import { Suspense } from "react";
import { AddRepForm } from "./AddRepForm";
import { BoxForm } from "./BoxForm";
import { DepopLinkForm, DepopSaleForm } from "./DepopPanel";
import { DeleteRep } from "./DeleteRep";
import { SHOPIFY, Todos } from "./Todos";
import { logout, markPaid, removeDepopSale, setCode, setInstagram, setSlug } from "./actions";
import { isAdmin } from "@/lib/admin-auth";
import { loadDepop } from "@/lib/depop";
import { boxesLive, hostCodesLive, repDiscountsLive } from "@/lib/flags";
import { loadRepRows, repLink, type RepRow } from "@/lib/reps";
import { BOX_MIN_UNITS, boxReady, SHOP_TIME_ZONE } from "@/lib/rules";
import { loadBoxes, type BoxView } from "@/lib/school-box";
import { priceText } from "@/lib/store";
import { loadTodos } from "@/lib/todo";
import { createAdminClient } from "@/lib/supabase/admin";

export const metadata: Metadata = { title: "Admin · Splashy Cam", robots: { index: false, follow: false } };

// The to-do list first (lib/todo.ts). Then reps: add one at the top (just a code, optionally an Instagram); one row each
// below with their code, link, visits, orders, units, owed and paid, editable and
// deletable. Reps who signed up themselves on /hosts show here too. Under it, read-only:
// rep applications (from /hosts) and reservations/waitlist.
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
  const db = createAdminClient();
  const [depop, rows, boxes, applications, reservations, waitlist] = await Promise.all([
    loadDepop(db),
    loadRepRows(db),
    loadBoxes(db),
    db
      .from("host_applications")
      .select("id, name, instagram, email, school, player_count, game_starts_on, game_ends_on, created_at")
      .order("created_at", { ascending: false }),
    db.from("reservations").select("id, name, instagram, email, school, host_code, created_at").order("created_at", { ascending: false }),
    db.from("waitlist").select("id, email, created_at").order("created_at", { ascending: false }),
  ]);
  for (const r of [applications, reservations, waitlist]) if (r.error) throw r.error;
  const todos = await loadTodos(db, hostCodesLive() && repDiscountsLive(), rows);
  // Reservations and the old email waitlist, newest first, in one list.
  const signups = [
    ...(reservations.data ?? []).map((r) => ({ ...r, kind: "reservation" as const })),
    ...(waitlist.data ?? []).map((w) => ({ ...w, kind: "waitlist" as const, name: null, instagram: null, school: null, host_code: null })),
  ].sort((a, b) => b.created_at.localeCompare(a.created_at));
  return (
    <div className="sc-admin__wrap">
      <div className="sc-admin__top">
        <h1 className="sc-admin__title">Splashy Cam</h1>
        <form action={logout}>
          <button className="sc-admin__link" type="submit">
            log out
          </button>
        </form>
      </div>
      <Todos todos={todos} />
      <section className="sc-admin__section">
        <h2>Depop ({depop.sales.length} sold)</h2>
        <p className="sc-admin__line">{depop.link ? `The Depop button is on. ${depop.taps} taps so far.` : "Paste your listing link to turn on the Depop button."}</p>
        <DepopLinkForm key={depop.link ?? "none"} link={depop.link} />
        <p className="sc-admin__line">Sold one on Depop? Log it here. Check your Depop messages for a rep&apos;s code first, and take it off your Shopify stock.</p>
        <DepopSaleForm reps={rows.filter((r) => r.discount_code).map((r) => ({ id: r.id, code: r.discount_code! }))} />
        {depop.sales.length > 0 && (
          <ul>
            {depop.sales.map((s) => (
              <li key={s.id}>
                {s.buyer} × {s.units} · {priceText(s.cents)} · {s.code ?? "no rep"} · {when(s.createdAt)} · {s.mailed ? "mailed" : "not mailed yet"}
                <form action={removeDepopSale.bind(null, s.id)}>
                  <button className="sc-admin__link" type="submit">
                    remove
                  </button>
                </form>
              </li>
            ))}
          </ul>
        )}
      </section>

      <section className="sc-admin__section">
        <h2>Reps ({rows.length})</h2>
        <AddRepForm />
        <RepTable rows={rows} taps={depop.tapsByHost} />
      </section>
      {(boxesLive() || boxes.length > 0) && <Boxes boxes={boxes} />}

      <section className="sc-admin__section">
        <h2>Rep applications ({applications.data?.length ?? 0})</h2>
        {applications.data?.length ? (
          <div className="sc-admin__table">
            <table>
              <thead>
                <tr>
                  <th>When</th>
                  <th>Name</th>
                  <th>Instagram</th>
                  <th>Email</th>
                  <th>School</th>
                  <th>Players</th>
                  <th>Game</th>
                </tr>
              </thead>
              <tbody>
                {applications.data.map((a) => (
                  <tr key={a.id}>
                    <td>{when(a.created_at)}</td>
                    <td>{a.name}</td>
                    <td>@{a.instagram}</td>
                    <td>{a.email}</td>
                    <td>{a.school}</td>
                    <td>{a.player_count}</td>
                    <td>
                      {a.game_starts_on}
                      {a.game_ends_on && ` → ${a.game_ends_on}`}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <p className="sc-admin__line">None yet.</p>
        )}
      </section>

      <section className="sc-admin__section">
        <h2>Reservations &amp; waitlist ({signups.length})</h2>
        {signups.length ? (
          <div className="sc-admin__table">
            <table>
              <thead>
                <tr>
                  <th>When</th>
                  <th>Name</th>
                  <th>Instagram</th>
                  <th>Email</th>
                  <th>School</th>
                  <th>Via rep</th>
                </tr>
              </thead>
              <tbody>
                {signups.map((s) => (
                  <tr key={`${s.kind}-${s.id}`}>
                    <td>{when(s.created_at)}</td>
                    <td>{s.name ?? <span className="sc-admin__small">email waitlist</span>}</td>
                    <td>{s.instagram && `@${s.instagram}`}</td>
                    <td>{s.email}</td>
                    <td>{s.school}</td>
                    <td>{s.host_code}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <p className="sc-admin__line">None yet.</p>
        )}
      </section>
    </div>
  );
}

const STAGE: Record<BoxView["stage"], (b: BoxView) => string> = {
  filling: (b) => `filling · ${BOX_MIN_UNITS - b.units} more needed by ${when(b.at!)}`,
  closing: (b) => `full · more can join until ${when(b.at!)}`,
  closed: () => "ready to ship",
  refund: () => "didn't fill",
  hostout: () => "off, never filled",
  shipped: (b) => (b.arrived ? "arrived · they're handing them out" : "shipped · waiting for them to say it's here"),
};

const SAID: Record<BoxView["orders"][number]["state"], string> = {
  yes: "✓ got it",
  us: "✓ you counted it",
  rep_no: "rep says they didn't get it",
  buyer_no: "says they didn't get it",
  waiting: "",
};

/** Where each school box is at and who's in it. Anything to do about one is in the to-do list. */
function Boxes({ boxes }: { boxes: BoxView[] }) {
  return (
    <section className="sc-admin__section">
      <h2>School boxes ({boxes.length})</h2>
      {boxes.length === 0 && <p className="sc-admin__line">None yet. A box shows here after its first order.</p>}
      {boxes.map((b) => (
        <div key={b.id}>
          <h3>
            {b.school ?? "No school"} · {b.code} · {b.units} in · {STAGE[b.stage](b)}
          </h3>
          <ul>
            {b.orders.map((o) => (
              <li key={o.id}>
                <a href={`${SHOPIFY}/orders/${o.shopifyId}`} target="_blank" rel="noreferrer">
                  {o.name}
                </a>{" "}
                × {o.units} · {o.email}
                {SAID[o.state] && ` · ${SAID[o.state]}`}
              </li>
            ))}
          </ul>
        </div>
      ))}
    </section>
  );
}

/** One editable cell: the value in an input and a save link. Keyed by value so it shows saved changes (e.g. a slug that followed the code). */
function InlineEdit({
  action,
  name,
  value,
  label,
  optional = false,
}: {
  action: (fd: FormData) => Promise<void>;
  name: string;
  value: string | null;
  label: string;
  optional?: boolean;
}) {
  return (
    <form action={action} className="sc-admin__cell">
      <input
        className="sc-field"
        name={name}
        defaultValue={value ?? ""}
        aria-label={label}
        placeholder={optional ? "none" : undefined}
        required={!optional}
        autoCapitalize="off"
        spellCheck={false}
      />
      <button className="sc-admin__link" type="submit">
        save
      </button>
    </form>
  );
}

const when = (iso: string) =>
  new Intl.DateTimeFormat("en-US", { timeZone: SHOP_TIME_ZONE, month: "short", day: "numeric", hour: "numeric", minute: "2-digit" }).format(
    new Date(iso),
  );

function RepTable({ rows, taps }: { rows: RepRow[]; taps: Record<string, number> }) {
  if (!rows.length) return <p className="sc-text">No reps yet.</p>;

  return (
    <div className="sc-admin__table">
      <table>
        <thead>
          <tr>
            <th>Code</th>
            <th>Slug</th>
            <th>Instagram</th>
            {boxesLive() && <th>School box</th>}
            <th>Visits</th>
            <th>Depop taps</th>
            <th>Orders via link</th>
            <th>Orders via code</th>
            <th>Units</th>
            <th>Owed</th>
            <th>Paid</th>
            <th></th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id}>
              <td>
                <InlineEdit key={`code-${r.discount_code}`} action={setCode.bind(null, r.id)} name="code" value={r.discount_code} label="Code" />
              </td>
              <td>
                <InlineEdit key={`slug-${r.slug}`} action={setSlug.bind(null, r.id)} name="slug" value={r.slug} label="Slug" />
                {r.slug && (
                  <a className="sc-admin__small" href={repLink(r.slug)} target="_blank" rel="noopener noreferrer">
                    splashycam.shop/{r.slug}
                  </a>
                )}
              </td>
              <td>
                <InlineEdit key={`ig-${r.instagram}`} action={setInstagram.bind(null, r.id)} name="instagram" value={r.instagram} label="Instagram" optional />
              </td>
              {boxesLive() && <td>
                <BoxForm
                  key={`box-${r.boxes_enabled}-${r.school}`}
                  hostId={r.id}
                  on={r.boxes_enabled}
                  school={r.school}
                />
                {r.boxes_enabled && (
                  <span className="sc-admin__small">{boxReady(r) ? "on, buyers can see it" : "waiting for them to accept on their page"}</span>
                )}
              </td>}
              <td>{r.link_visits}</td>
              <td>{taps[r.id] ?? 0}</td>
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
              <td>
                <DeleteRep hostId={r.id} code={r.discount_code} />
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
