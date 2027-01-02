import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { acceptBox, boxArrived, declineBox, markHandoff } from "../actions";
import { BoxAccept } from "../_components/BoxAccept";
import { CopyLink } from "../_components/CopyLink";
import { INSTAGRAM, Logo } from "../../_components/Site";
import { dollars } from "@/lib/host-dashboard";
import { boxesLive, hostCodesLive } from "@/lib/flags";
import type { HostOrderView } from "@/lib/host-dashboard";
import { loadHostDashboard } from "@/lib/host-data";
import { MAIL_COUNT_DAYS } from "@/lib/settle";
import { repLink } from "@/lib/reps";
import { addressLines } from "@/lib/school-box";
import { BOX_MIN_UNITS, boxReady, HOST_CUT_CENTS, SHOP_TIME_ZONE, UNIT_PRICE_CENTS } from "@/lib/rules";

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

const shipTime = (iso: string) =>
  new Intl.DateTimeFormat("en-US", { timeZone: SHOP_TIME_ZONE, weekday: "short", month: "short", day: "numeric", hour: "numeric" }).format(new Date(iso));

async function Dashboard({
  params,
}: {
  params: PageProps<"/h/[token]">["params"];
}) {
  const { token } = await params;
  const data = await loadHostDashboard(token);
  if (!data) notFound();
  const { host, dashboard, money } = data;
  const shareUrl = host.slug ? repLink(host.slug) : `${SITE}/?host=${encodeURIComponent(host.code)}`;
  const box = dashboard.openBox;
  const live = boxesLive(); // a box only shows once it's turned on in /admin
  const invited = live && host.boxes_enabled && !boxReady(host);
  const taking = live && boxReady(host) && box?.stage !== "closed" && box?.stage !== "refund";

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
          post this on your story
        </h2>
        {/* eslint-disable-next-line @next/next/no-img-element -- made on the fly for this rep */}
        <img className="sc-hostdash__story" src={`/h/${token}/story`} alt="Your story graphic, with your code on it" width={1080} height={1920} loading="lazy" />
        <a className="sc-btn sc-btn--wide" href={`/h/${token}/story`} download={`splashy-cam-${host.slug ?? "rep"}.png`}>
          Download it
        </a>
        <p className="sc-hint">Add your link with Instagram&apos;s link sticker.</p>
      </section>

      {hostCodesLive() && host.discount_code && (
        <section className="sc-card sc-hostdash__card" aria-labelledby="code-title">
          <h2 className="sc-hostdash__h" id="code-title">
            your code
          </h2>
          <p className="sc-hostdash__code">{host.discount_code}</p>
          <p className="sc-hint">
            Buying on Depop? They message us this code after. On our site, your link adds it for them.
          </p>
        </section>
      )}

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
        {dollars(HOST_CUT_CENTS.alone)} for every one sold through your link or with your code
        {taking && `, ${dollars(HOST_CUT_CENTS.box)} on every school box one`}.{money.pendingCents > 0 && ` ${dollars(money.pendingCents)} more once we know people got theirs.`} Cancelled orders don&apos;t count.
      </p>

      {invited && (
        <section className="sc-card sc-hostdash__card" aria-labelledby="invite-title">
          <h2 className="sc-hostdash__h" id="invite-title">
            want a school box?
          </h2>
          <ol className="sc-text sc-boxsteps">
            <li>your players pay {dollars(UNIT_PRICE_CENTS.box)} instead of {dollars(UNIT_PRICE_CENTS.alone)}, and you earn {dollars(HOST_CUT_CENTS.box)} each.</li>
            <li>once {BOX_MIN_UNITS} are in, the last people get 2 days to join. then we ship them all to you, free.</li>
            <li>you hand them out and mark each person here. {dollars(HOST_CUT_CENTS.box)} gets added for each one who got theirs.</li>
          </ol>
          <BoxAccept action={acceptBox.bind(null, token)} />
          <form action={declineBox.bind(null, token)}>
            <button className="sc-admin__link" type="submit">
              no thanks
            </button>
          </form>
        </section>
      )}

      {live && boxReady(host) && (
        <section className="sc-card sc-hostdash__card" aria-labelledby="box-title">
          <h2 className="sc-hostdash__h" id="box-title">
            your school box
          </h2>
          <div className="sc-progress" role="img" aria-label={`${box?.units ?? 0} of ${BOX_MIN_UNITS} in`}>
            <div className="sc-progress__fill" style={{ width: `${Math.min(100, ((box?.units ?? 0) / BOX_MIN_UNITS) * 100)}%` }} />
          </div>
          <p className="sc-text">
            <strong>{!box || box.stage === "filling" || box.stage === "refund" ? `${box?.units ?? 0} of ${BOX_MIN_UNITS} in` : `${box.units} in`}</strong>
            {!box && ". it opens with your first order."}
            {box?.stage === "filling" && `. ${BOX_MIN_UNITS - box.units} more and it ships. if it's not full by ${shipDate(box.at)}, everyone gets refunded.`}
            {box?.stage === "closing" && `. it's full! people can still join until ${shipTime(box.at)}, then we ship it.`}
            {box?.stage === "closed" && ". closed. we're packing it now. the next box opens after this one ships."}
            {box?.stage === "refund" && ". it didn't fill in time, so we're refunding everyone. you can start a new one after."}
          </p>
          <p className="sc-hint">ships to {addressLines(host.ship_to).slice(1).join(", ")}. wrong, or can&apos;t do it anymore? DM @{INSTAGRAM}.</p>
        </section>
      )}

      {dashboard.incoming.map((b) => (
        <section key={b.id} className="sc-card sc-hostdash__card">
          <h2 className="sc-hostdash__h">{b.arrived ? "hand them out" : "your box is on the way"}</h2>
          <p className="sc-text">{b.arrived ? `mark everyone below, even if they didn't get theirs. ${b.left} left.` : `${b.units} inside. tap this when it shows up.`}</p>
          {!b.arrived && (
            <form action={boxArrived.bind(null, token, b.id)}>
              <button className="sc-btn sc-btn--wide" type="submit">
                It&apos;s here
              </button>
            </form>
          )}
        </section>
      ))}

      {live && !host.boxes_enabled && !box && (
        <p className="sc-hint">
          Want {dollars(HOST_CUT_CENTS.box)} each instead? Ask us for a school box: your players pay {dollars(UNIT_PRICE_CENTS.box)}, we ship them
          all to you, you hand them out. DM @{INSTAGRAM} and we&apos;ll turn it on.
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
                <OrderState o={o} token={token} />
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  );
}

/** Whether this person got theirs, and the rep's yes / no for box orders. */
function OrderState({ o, token }: { o: HostOrderView; token: string }) {
  const say = (what: "gave" | "didnt" | "undo", label: string, big = false) => (
    <form action={markHandoff.bind(null, token, o.id, what)}>
      <button className={big ? "sc-btn sc-btn--wide" : "sc-admin__link"} type="submit">
        {label}
      </button>
    </form>
  );
  switch (o.state) {
    case "us":
      return <p className="sc-hint">✓ they got it.</p>;
    case "yes":
      return (
        <>
          <p className="sc-hint">✓ they got it.</p>
          {o.shipping === "box" && say("undo", "undo")}
        </>
      );
    case "buyer_no":
      return (
        <p className="sc-hint">
          <strong>they say they didn&apos;t get it</strong>, so it doesn&apos;t count right now. ask them about it. they can switch it back to yes on the order page in their email. still stuck? DM @{INSTAGRAM}.
        </p>
      );
    case "rep_no":
      return (
        <>
          <p className="sc-hint">you said they didn&apos;t get it. we&apos;ll sort it out with them.</p>
          {say("undo", "undo")}
        </>
      );
  }
  if (o.shipping === "alone") return <p className="sc-hint">ships straight to them. it counts {MAIL_COUNT_DAYS} days after we mail it, unless they say it never came.</p>;
  if (!o.boxArrived) return <p className="sc-hint">comes in your school box.</p>;
  return (
    <>
      {say("gave", "i gave it to them", true)}
      {say("didnt", "they didn't get one")}
    </>
  );
}
