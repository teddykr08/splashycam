import type { Metadata } from "next";
import { Suspense } from "react";
import { Clip, Footer, Logo, spin360 } from "../_components/Site";
import { BuyForm, ReserveForm } from "../_components/OrderForms";
import { DepopOption } from "../_components/DepopOption";
import { CodeForm } from "../_components/CodeForm";
import { Questions } from "../_components/Questions";
import { Spin360 } from "../_components/Spin360";
import { GAME_CODE } from "@/lib/attribution";
import { firstParam, getStorefront } from "@/lib/storefront";

export const metadata: Metadata = {
  title: "Buy Splashy Cam",
  description: "Put a scope on your water gun. Your phone clips on top or on the side and films every elimination.",
};

// The simple buy page behind every "Buy now": product, drag-to-rotate 360,
// quantity, total, checkout. ?host= rides along to the cart attribute.
// Sold out or not open yet: same waitlist/reservation form as "/".
export default function BuyPage({ searchParams }: PageProps<"/buy">) {
  const spin = spin360("drag");
  return (
    <>
      <main>
        <section className="sc-section sc-hero sc-buypage">
          <div className="sc-wrap sc-stack">
            <Logo href="/" />
            <h1 className="sc-title sc-pitch">Splashy Cam</h1>
            <p className="sc-text sc-buypage__sub">your phone goes on top or on the side. same mount.</p>
            {spin ? <Spin360 src={spin.src} poster={spin.poster} title="Splashy Cam mount, 3D view" drag priority tour /> : <Clip small />}
            <p className="sc-text sc-buypage__box">you get the mount and strap. water gun and phone not included.</p>
            <div className="sc-signup" id="get-yours">
              <Suspense fallback={<div className="sc-order-placeholder" aria-busy="true" />}>
                <BuyPanel searchParams={searchParams} />
              </Suspense>
            </div>
            <Suspense fallback={<Questions order />}>
              <BuyQuestions searchParams={searchParams} />
            </Suspense>
          </div>
        </section>
      </main>
      <Footer />
    </>
  );
}

async function BuyQuestions({ searchParams }: { searchParams: PageProps<"/buy">["searchParams"] }) {
  const params = await searchParams;
  const { visit } = await getStorefront(firstParam(params.host), firstParam(params.code));
  return <Questions order box={visit.box !== null} depop={visit.depop} />;
}

async function BuyPanel({ searchParams }: { searchParams: PageProps<"/buy">["searchParams"] }) {
  const params = await searchParams;
  const { visit, state } = await getStorefront(firstParam(params.host), firstParam(params.code));
  const typed = firstParam(params.code)?.trim() || null;
  const won = firstParam(params.win) === "1" || typed?.toUpperCase() === GAME_CODE;
  // ?win=1: they beat the scope game (10% off, unless a rep's code is on).
  if (state === "open") {
    return (
      <>
        {!visit.hostCode && <CodeForm tried={won ? null : typed} />}
        {/* keyed so a newly applied code starts the form fresh */}
        {visit.depop && (
          <>
            <DepopOption hostCode={visit.hostCode} code={visit.discountCode} />
            <h2 className="sc-when sc-when--or">or buy it here</h2>
          </>
        )}
        <BuyForm key={visit.hostCode ?? "none"} visit={visit} won={won} />
      </>
    );
  }
  if (state === "soldout") {
    return (
      <>
        <h2 className="sc-when sc-when--soldout">sold out, join the waitlist</h2>
        <ReserveForm visit={visit} />
      </>
    );
  }
  return (
    <>
      <h2 className="sc-when">Launching January.</h2>
      <p className="sc-text">reserve yours, pay at launch.</p>
      <ReserveForm visit={visit} />
    </>
  );
}
