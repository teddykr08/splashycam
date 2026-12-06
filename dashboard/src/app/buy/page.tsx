import type { Metadata } from "next";
import { Suspense } from "react";
import { Footer, Logo, SPIN_FILES } from "../_components/Site";
import { BuyForm, ReserveForm } from "../_components/OrderForms";
import { Spin360 } from "../_components/Spin360";
import { priceLines } from "@/lib/store";
import { firstParam, getStorefront } from "@/lib/storefront";

export const metadata: Metadata = {
  title: "Buy Splashy Cam",
  description: "A phone mount for any water gun. Film your kills hands free.",
};

// The simple buy page behind every "Buy now": product, drag-to-rotate 360,
// quantity, total, checkout. ?host= rides along to the cart attribute.
// Sold out or not open yet: same waitlist/reservation form as "/".
export default function BuyPage({ searchParams }: PageProps<"/buy">) {
  return (
    <>
      <main>
        <section className="sc-section sc-hero sc-buypage">
          <div className="sc-wrap sc-stack">
            <Logo href="/" />
            <h1 className="sc-title sc-pitch">Splashy Cam</h1>
            <p className="sc-text sc-buypage__sub">the phone mount for any water gun.</p>
            <div className="sc-spin">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img className="sc-spin__poster" src="/360/mount.webp" width={720} height={570} alt="Splashy Cam phone mount" fetchPriority="high" />
            </div>
            <details>
              <summary>View mount in 360°</summary>
              <Spin360 src={`/${SPIN_FILES.drag}`} poster="/360/mount.webp" title="Splashy Cam 360° view, drag to rotate" drag />
            </details>
            <div className="sc-signup" id="get-yours">
              <Suspense fallback={<div className="sc-order-placeholder" aria-busy="true" />}>
                <BuyPanel searchParams={searchParams} />
              </Suspense>
            </div>
          </div>
        </section>
      </main>
      <Footer />
    </>
  );
}

async function BuyPanel({ searchParams }: { searchParams: PageProps<"/buy">["searchParams"] }) {
  const { visit, state } = await getStorefront(firstParam((await searchParams).host));
  if (state === "open") return <BuyForm visit={visit} prices={priceLines()} />;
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
