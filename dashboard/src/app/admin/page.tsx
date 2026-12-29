import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { connection } from "next/server";
import { Suspense } from "react";
import { AddRepForm } from "./AddRepForm";
import { BoxForm } from "./BoxForm";
import { DeleteRep } from "./DeleteRep";
import { codeIsInShopify, countDelivered, logout, markBoxShipped, markPaid, setCode, setInstagram, setSlug } from "./actions";
import { isAdmin } from "@/lib/admin-auth";
import { hostCodesLive } from "@/lib/flags";
import { loadRepRows, repLink, type RepRow } from "@/lib/reps";
import { BOX_MIN_UNITS, boxReady, SHOP_TIME_ZONE } from "@/lib/rules";
import { loadBoxes, loadOrderChecks, loadStrayBoxOrders, type BoxView, type OrderCheck, type StrayOrder } from "@/lib/school-box";
import { priceText } from "@/lib/store";
import { createAdminClient } from "@/lib/supabase/admin";

export const metadata: Metadata = { title: "Admin · Splashy Cam", robots: { index: false, follow: false } };

// Reps: add one at the top (just a code, optionally an Instagram); one row each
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
  const [rows, boxes, strays, checks, applications, reservations, waitlist] = await Promise.all([
    loadRepRows(db),
    loadBoxes(db),
    loadStrayBoxOrders(db),
    loadOrderChecks(db),
    db
      .from("host_applications")
      .select("id, name, instagram, email, school, player_count, game_starts_on, game_ends_on, created_at")
      .order("created_at", { ascending: false }),
    db.from("reservations").select("id, name, instagram, email, school, host_code, created_at").order("created_at", { ascending: false }),
    db.from("waitlist").select("id, email, created_at").order("created_at", { ascending: false }),
  ]);
  for (const r of [applications, reservations, waitlist]) if (r.error) throw r.error;
  // Reservations and the old email waitlist, newest first, in one list.
  const signups = [
    ...(reservations.data ?? []).map((r) => ({ ...r, kind: "reservation" as const })),
    ...(waitlist.data ?? []).map((w) => ({ ...w, kind: "waitlist" as const, name: null, instagram: null, school: null, host_code: null })),
  ].sort((a, b) => b.created_at.localeCompare(a.created_at));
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
      <Boxes boxes={boxes} strays={strays} />
      <Checks checks={checks} />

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

const CANCEL = "in Shopify open each order, More actions, Cancel order, with a full refund. just pressing Refund doesn't clear it here";

/** This store's Shopify admin. */
const SHOPIFY_ORDERS = "https://admin.shopify.com/store/nki1un-ai/orders";

const STAGE: Record<BoxView["stage"], (b: BoxView) => string> = {
  filling: (b) => `filling · ${BOX_MIN_UNITS - b.units} more needed · refund if not full by ${when(b.at!)}`,
  closing: (b) => `full · more can join until ${when(b.at!)} · don't ship yet`,
  closed: () => "READY TO SHIP",
  refund: () => `DIDN'T FILL: ${CANCEL}`,
  hostout: () => `BOX IS OFF AND NEVER FILLED: ${CANCEL}`,
  shipped: (b) => (b.arrived ? "arrived · they're handing them out" : "shipped · waiting for them to say it's here"),
};

const SAID: Record<BoxView["orders"][number]["state"], string> = {
  yes: "✓ got it",
  us: "buyer says no, you counted it anyway",
  rep_no: "rep says they didn't get it",
  buyer_no: "BUYER SAYS THEY DIDN'T GET IT",
  waiting: "",
};

/** Orders where the rep's pay or a refund is up to us. */
function Checks({ checks }: { checks: OrderCheck[] }) {
  return (
    <section className="sc-admin__section">
      <h2>Didn&apos;t get it ({checks.length})</h2>
      <p className="sc-admin__line">
the rep isn&apos;t paid for these. {CANCEL}, or send another. if you&apos;re sure they got it (tracking, or the rep and buyer sorted it out), press &quot;count it anyway&quot;.
      </p>
      <ul>
        {checks.map((o) => (
          <li key={o.id}>
            {o.name} × {o.units} · {o.email} · {o.shipping === "box" ? "school box" : "mailed"} · {o.rep ?? "no rep"} · ordered {o.ordered}
            {SAID[o.state] && ` · ${SAID[o.state]}`}{" "}
            {o.state === "buyer_no" && (
              <form action={countDelivered.bind(null, o.id)} style={{ display: "inline" }}>
                <button className="sc-admin__link" type="submit">
                  count it anyway
                </button>
              </form>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}

/** School boxes that need something: who's in, where it goes, and what to do next. */
function Boxes({ boxes, strays }: { boxes: BoxView[]; strays: StrayOrder[] }) {
  return (
    <section className="sc-admin__section">
      <h2>School boxes ({boxes.length})</h2>
      {strays.length > 0 && (
        <div>
          <p className="sc-admin__line">
            <strong>PAID, BUT THE BOX WAS OFF: {CANCEL}</strong>
          </p>
          <ul>
            {strays.map((o) => (
              <li key={o.id}>
                {o.name} × {o.units} · {o.email}
              </li>
            ))}
          </ul>
        </div>
      )}
      {boxes.length === 0 && <p className="sc-admin__line">None yet. A box shows here after its first order.</p>}
      {boxes.map((b) => (
        <div key={b.id}>
          <h3>
            {b.school ?? "No school"} · {b.code} · {b.units} to pack
          </h3>
          <p className="sc-admin__line">
            <strong>{STAGE[b.stage](b)}</strong>
          </p>
          <p className="sc-admin__line">rep earns {priceText(b.cutCents)}, owed as they mark people</p>
          <p className="sc-admin__line">ship to: {b.address.join(", ")}</p>
          {(b.stage === "closed" || (b.stage === "shipped" && !b.arrived)) && (
            <p className="sc-admin__line">
              <strong>once it&apos;s shipped, tap each name below and press &quot;Mark as fulfilled&quot; in Shopify, with the email to the customer on.</strong> that&apos;s what tells them it&apos;s on the way. don&apos;t add the tracking number, it&apos;s the host&apos;s package.
            </p>
          )}
          <ul>
            {b.orders.map((o) => (
              <li key={o.id}>
                <a href={`${SHOPIFY_ORDERS}/${o.shopifyId}`} target="_blank" rel="noreferrer">
                  {o.name}
                </a>{" "}
                × {o.units} · {o.email}
                {SAID[o.state] && ` · ${SAID[o.state]}`}
              </li>
            ))}
          </ul>
          {b.stage === "closed" && (
            <form action={markBoxShipped.bind(null, b.id)}>
              <button className="sc-btn sc-admin__pay" type="submit">
                mark shipped
              </button>
            </form>
          )}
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

function RepTable({ rows, codesLive }: { rows: RepRow[]; codesLive: boolean }) {
  if (!rows.length) return <p className="sc-text">No reps yet.</p>;

  return (
    <div className="sc-admin__table">
      <table>
        <thead>
          <tr>
            <th>Code</th>
            <th>Slug</th>
            <th>Instagram</th>
            <th>School box</th>
            <th>Visits</th>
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
                {codesLive && r.discount_code && !r.shopify_discount_id && (
                  <form action={codeIsInShopify.bind(null, r.id)}>
                    <span className="sc-admin__small sc-error">works on our site, but not typed at Shopify checkout yet</span>{" "}
                    <button className="sc-admin__link" type="submit">
                      i made it in Shopify
                    </button>
                  </form>
                )}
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
              <td>
                <BoxForm
                  key={`box-${r.boxes_enabled}-${r.school}`}
                  hostId={r.id}
                  on={r.boxes_enabled}
                  school={r.school}
                />
                {r.boxes_enabled && (
                  <span className="sc-admin__small">{boxReady(r) ? "on, buyers can see it" : "waiting for them to accept on their page"}</span>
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
