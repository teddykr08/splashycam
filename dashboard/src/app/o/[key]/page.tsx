import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { answerGotIt } from "../actions";
import { GotItButtons } from "../_components/GotItButtons";
import { INSTAGRAM, Logo } from "../../_components/Site";
import { loadBuyerViews } from "@/lib/buyer-data";
import { parseBuyerKey } from "@/lib/buyer-link";
import type { BuyerView } from "@/lib/buyer-view";
import { SHOP_TIME_ZONE } from "@/lib/rules";

// The buyer's order page, linked from their Shopify emails. The key in the link
// is the only way in. Never indexed.
export const metadata: Metadata = {
  title: "Your Splashy Cam order",
  robots: { index: false, follow: false },
};

export default function BuyerOrderPage({ params }: PageProps<"/o/[key]">) {
  return (
    <main className="sc-section sc-buyer">
      <div className="sc-wrap sc-stack">
        <Logo href="/" />
        <Suspense fallback={<p className="sc-text">Loading your order…</p>}>
          <BuyerOrders params={params} />
        </Suspense>
      </div>
    </main>
  );
}

const day = (value: string) =>
  new Intl.DateTimeFormat("en-US", {
    timeZone: value.length === 10 ? "UTC" : SHOP_TIME_ZONE, // YYYY-MM-DD is already a shop-time date
    weekday: "short",
    month: "short",
    day: "numeric",
  }).format(new Date(value.length === 10 ? `${value}T12:00:00Z` : value));

function statusLine(v: BuyerView): string {
  switch (v.stage) {
    case "cancelled":
      return "this order was cancelled.";
    case "box_filling":
      return v.shipsBy ? `your school box is full. it ships to your host after ${day(v.shipsBy)}.` : "your school box is still filling up. it ships once 3 are in.";
    case "box_on_the_way":
      return "your school box is on its way to your host.";
    case "at_host":
      return "your host has it. go get it!";
    case "handed_off":
      return "your host says they gave it to you.";
    case "solo_preparing":
      return v.shipsBy ? `ships to you ${day(v.shipsBy)}.` : "ships to you soon.";
    case "solo_shipped":
      return "we mailed it. it's on its way to you, or already there.";
  }
}

async function BuyerOrders({ params }: { params: PageProps<"/o/[key]">["params"] }) {
  const key = parseBuyerKey((await params).key);
  if (!key) notFound();
  const views = await loadBuyerViews(key);

  // The email can beat our copy of the order by a moment.
  if (!views.length) {
    return (
      <>
        <h1 className="sc-title sc-pitch">almost there</h1>
        <p className="sc-text">we&apos;re setting up your order. refresh this page in a minute.</p>
      </>
    );
  }

  return (
    <>
      <h1 className="sc-title sc-pitch">hey {views[0].firstName} 👋</h1>
      {views.map((v) => (
        <OrderCard key={v.id} v={v} buyerKey={key} />
      ))}
      <p className="sc-hint">something wrong? DM @{INSTAGRAM} or email splashycam.shop@gmail.com.</p>
    </>
  );
}

function OrderCard({ v, buyerKey }: { v: BuyerView; buyerKey: string }) {
  return (
    <>
      <p className="sc-text">
        {v.units} × Splashy Cam · {v.shipping === "box" ? "school box" : "ship to me"}
      </p>
      <p className="sc-buyer__status">{statusLine(v)}</p>

      {!v.canConfirm && v.stage !== "cancelled" && (
        <p className="sc-text">
          {v.shipping === "box"
            ? "when your host gives it to you, they mark it, and that counts as a yes from you. if they mark it and you never got it, come back here and tap no."
            : v.countsOn
              ? `if it hasn't shown up by ${day(v.countsOn)}, come back here and tap no.`
              : "you'll get an email when it ships. if it never shows up, come back here and tap no."}
        </p>
      )}

      {v.canConfirm && (
        <section className="sc-card sc-buyer__card">
          <h2 className="sc-hostdash__h">did you get it?</h2>
          <GotItButtons current={v.response} action={answerGotIt.bind(null, buyerKey, v.id)} />
        </section>
      )}
    </>
  );
}
