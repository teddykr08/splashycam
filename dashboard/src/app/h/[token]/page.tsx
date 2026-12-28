import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { CopyLink } from "../_components/CopyLink";
import { INSTAGRAM, Logo } from "../../_components/Site";
import { dollars } from "@/lib/host-dashboard";
import { HOST_CODE_OFF_PERCENT } from "@/lib/attribution";
import { boxesLive, hostCodesLive } from "@/lib/flags";
import { loadHostDashboard } from "@/lib/host-data";
import { repLink } from "@/lib/reps";
import { boxClosesAt, boxTakingOrders, HOST_CUT_CENTS, HOST_CUT_PERCENT, SHOP_TIME_ZONE, UNIT_PRICE_CENTS } from "@/lib/rules";

// A rep's private dashboard. The token in the URL is the only key: never
// indexed, never linked from anywhere public.
export const metadata: Metadata = {
  title: "Your Splashy Cam dashboard",
  robots: { index: false, follow: false },
};

const SITE = "https://www.splashycam.shop";

export default function HostDashboardPage({ params }: PageProps<"/h/[token]">) {
  return (
    <main className="sc-section sc-hostdash">
      <div className="sc-wrap sc-stack">
        <Logo href="/" />
        <Suspense fallback={<p className="sc-text">Loading your dashboard…</p>}>
          <Dashboard params={params} />
        </Suspense>
      </div>
    </main>
  );
}

const shipDate = (iso: string) =>
  new Intl.DateTimeFormat("en-US", {
    timeZone: SHOP_TIME_ZONE,
    weekday: "short",
    month: "short",
    day: "numeric",
  }).format(new Date(iso));

async function Dashboard({
  params,
}: {
  params: PageProps<"/h/[token]">["params"];
}) {
  const { token } = await params;
  const data = await loadHostDashboard(token);
  if (!data) notFound();
  const { host, dashboard, reservations, money } = data;
  const shareUrl = host.slug ? repLink(host.slug) : `${SITE}/?host=${encodeURIComponent(host.code)}`;
  const box = dashboard.openBox;
  const live = boxesLive(); // a box only shows once it's turned on in /admin
  const taking = live && boxTakingOrders(host, new Date());

  return (
    <>
      <h1 className="sc-title sc-pitch">hey {host.name?.split(" ")[0] || (host.instagram ? `@${host.instagram}` : "there")} 👋</h1>

      <section
        className="sc-card sc-hostdash__card"
        aria-labelledby="share-title"
      >
        <h2 className="sc-hostdash__h" id="share-title">
          your link
        </h2>
        <p className="sc-hint">
          Share it with your players. Every order through it counts for you.
        </p>
        <CopyLink url={shareUrl} />
      </section>

      <section className="sc-card sc-hostdash__card" aria-labelledby="post-title">
        <h2 className="sc-hostdash__h" id="post-title">
          a text you can send
        </h2>
        <CopyLink
          id="share-text"
          label="A text to send your players"
          button="Copy text"
          url={
            taking
              ? `this puts ur phone on ur water gun like a scope so u film ur kills. ${dollars(UNIT_PRICE_CENTS.box)} if u order w me by ${shipDate(boxClosesAt(host.game_starts_at)!.toISOString())}, i'll hand it to u: ${shareUrl}`
              : `this puts ur phone on ur water gun like a scope so u film ur kills. ${HOST_CODE_OFF_PERCENT}% off w my link: ${shareUrl}`
          }
        />
        <a className="sc-btn sc-btn--wide" href={`/h/${token}/story`} download={`splashy-cam-${host.slug ?? "rep"}.png`}>
          Download your story graphic
        </a>
      </section>

      {hostCodesLive() && host.discount_code && (
        <section className="sc-card sc-hostdash__card" aria-labelledby="code-title">
          <h2 className="sc-hostdash__h" id="code-title">
            your code
          </h2>
          <p className="sc-hostdash__code">{host.discount_code}</p>
          <p className="sc-hint">
            No link? They type this on splashycam.shop/buy. Same price, and it still counts for you.
          </p>
        </section>
      )}

      <div className="sc-card sc-stat sc-hostdash__reserved">
        <span className="sc-stat__label">
          reserved at {host.school ?? "your school"}
        </span>
        <strong className="sc-stat__num">{reservations}</strong>
        <span className="sc-hint">
          {reservations === 0
            ? "No one yet. Share your link so they can reserve."
            : reservations === 1
              ? "person has reserved one so far."
              : "people have reserved one so far."}
        </span>
      </div>

      <section className="sc-hostdash__money" aria-label="Your earnings">
        <div className="sc-card sc-stat">
          <span className="sc-stat__label">owed</span>
          <strong className="sc-stat__num">
            {dollars(money.owedCents)}
          </strong>
        </div>
        <div className="sc-card sc-stat">
          <span className="sc-stat__label">paid out</span>
          <strong className="sc-stat__num">
            {dollars(money.paidCents)}
          </strong>
        </div>
      </section>
      <p className="sc-hint sc-hostdash__pending">
        {HOST_CUT_PERCENT}% of every unit sold through your link or code
        {taking && `, ${dollars(HOST_CUT_CENTS.box)} on every school box one`}. Cancelled orders don&apos;t count.
      </p>

      {(taking || (live && box)) && (
        <section className="sc-card sc-hostdash__card" aria-labelledby="box-title">
          <h2 className="sc-hostdash__h" id="box-title">
            your school box
          </h2>
          <p className="sc-text">
            <strong>{box?.orders ?? 0}</strong> {box?.orders === 1 ? "order" : "orders"} so far · goal is 5
            {taking && ` · closes ${shipDate(boxClosesAt(host.game_starts_at)!.toISOString())}`}
          </p>
          <p className="sc-hint">
            They pick &quot;School box&quot; on your link and pay {dollars(UNIT_PRICE_CENTS.box)} instead of {dollars(UNIT_PRICE_CENTS.alone)}.
            When it closes we ship everything to you in one box, and you hand them out. Everyone&apos;s name is in the list below.
          </p>
        </section>
      )}

      {live && !taking && !box && (
        <p className="sc-hint">
          Want {dollars(HOST_CUT_CENTS.box)} each instead? Ask us for a school box: your players pay {dollars(UNIT_PRICE_CENTS.box)}, we ship them
          all to you, you hand them out. DM @{INSTAGRAM} the day your game starts.
        </p>
      )}

      <section className="sc-hostdash__orders" aria-labelledby="orders-title">
        <h2 className="sc-hostdash__h" id="orders-title">
          orders
        </h2>
        {dashboard.orders.length === 0 ? (
          <p className="sc-text">
            No orders yet. Share your link to get the first one.
          </p>
        ) : (
          <ul className="sc-orderlist">
            {dashboard.orders.map((o) => (
              <li key={o.id} className="sc-card sc-order">
                <div className="sc-order__top">
                  <strong className="sc-order__name">{o.buyerName}</strong>
                  <span className="sc-order__meta">
                    {o.units} ×{" "}
                    {o.shipping === "box" ? "school box" : "ship to me"}
                  </span>
                </div>
                <p className="sc-hint">
                  {o.shipping === "box" ? "Comes in your school box. Hand it to them when it gets to you." : "Ships straight to them."}
                </p>
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  );
}
