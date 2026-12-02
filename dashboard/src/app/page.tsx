import Link from "next/link";
import { Suspense } from "react";
import { Clip, clipSrc, Footer, Logo, spin360 } from "./_components/Site";
import { LazyClip } from "./_components/LazyClip";
import { ReserveForm } from "./_components/OrderForms";
import { Reveal } from "./_components/Reveal";
import { Spin360 } from "./_components/Spin360";
import { StickyBuy } from "./_components/StickyBuy";
import { buyHref, priceLines } from "@/lib/store";
import { firstParam, getStorefront } from "@/lib/storefront";

const BENEFITS: { title: string; text: string }[] = [
  { title: "clips onto any water gun", text: "pistols, soakers, the big ones. snaps on in seconds." },
  { title: "never miss filming a kill", text: "your phone's already rolling before they see you." },
  { title: "films from the gun's pov", text: "every shot, straight down the barrel." },
  { title: "made for senior assassin", text: "proof nobody can argue with." },
  { title: "free shipping", text: "straight to your door, nothing extra at checkout." },
];

type SearchParams = PageProps<"/">["searchParams"];

// "/" is the whole store: one product. "Buy now" opens /buy (quantity + checkout).
// Sold out: the reservation form is the waitlist. Store closed (STORE_OPEN off):
// free reservations, and no prices anywhere. Affiliates have their own page at /hosts.
export default function ProductPage({ searchParams }: PageProps<"/">) {
  const spin = spin360("auto");
  const clip = clipSrc();
  return (
    <>
      <Link href="/hosts" className="sc-topbar">
        Want to be part of something and make some money? <strong>Become an affiliate</strong> <span aria-hidden="true">→</span>
      </Link>
      <main>
        <section className="sc-section sc-hero sc-hero--sell">
          <div className="sc-heroGrid">
            <div className="sc-heroGrid__logo">
              <Logo />
            </div>
            <h1 className="sc-title sc-pitch sc-heroGrid__pitch">A phone mount for any water gun. Film your kills hands free.</h1>
            <div className="sc-heroGrid__visual">
              {spin ? (
                <Spin360 src={spin.src} poster={spin.poster} title="Splashy Cam, spinning 360°" priority />
              ) : (
                <Clip />
              )}
            </div>
            <div className="sc-signup sc-heroGrid__cta" id="get-yours">
              <Suspense fallback={<div className="sc-buy sc-buy--loading" aria-busy="true" />}>
                <TopCta searchParams={searchParams} />
              </Suspense>
            </div>
          </div>
        </section>

        <section className="sc-section sc-benefits" aria-label="Why Splashy Cam">
          <Reveal className="sc-wrap sc-benefits__list">
            {BENEFITS.map((b, i) => (
              <div key={b.title} className="sc-card sc-benefit" data-reveal="" style={{ "--i": i } as React.CSSProperties}>
                <h2 className="sc-benefit__title">{b.title}</h2>
                <p className="sc-benefit__text">{b.text}</p>
              </div>
            ))}
          </Reveal>
        </section>

        {spin && clip && (
          <section className="sc-section sc-action" aria-label="See it in action">
            <div className="sc-wrap sc-stack">
              <h2 className="sc-when">see it in action</h2>
              <LazyClip src={clip} />
            </div>
          </section>
        )}

        <section className="sc-section sc-final">
          <div className="sc-wrap sc-stack">
            <h2 className="sc-when">your next kill, on camera.</h2>
            <Suspense fallback={<div className="sc-buy sc-buy--loading" aria-busy="true" />}>
              <BottomCta searchParams={searchParams} />
            </Suspense>
          </div>
        </section>
      </main>
      <Footer />
    </>
  );
}

/** The big orange button with the price next to it. */
function BuyNow({ href, id }: { href: string; id: string }) {
  return (
    <div className="sc-buy" id={id}>
      <Link href={href} className="sc-btn sc-buynow">
        Buy now
      </Link>
      <p className="sc-buy__price">{priceLines().alone}</p>
    </div>
  );
}

/** Reads ?host= per request: Buy now (open), the waitlist (sold out) or reservations (closed). */
async function TopCta({ searchParams }: { searchParams: SearchParams }) {
  const { visit, state } = await getStorefront(firstParam((await searchParams).host));
  if (state === "open") {
    const href = buyHref(visit.hostCode);
    return (
      <>
        <BuyNow href={href} id="buy-top" />
        <StickyBuy href={href} price={priceLines().alone} />
      </>
    );
  }
  if (state === "soldout") {
    // Sold out: the reservation form doubles as the waitlist.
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

async function BottomCta({ searchParams }: { searchParams: SearchParams }) {
  const { visit, state } = await getStorefront(firstParam((await searchParams).host));
  if (state === "open") return <BuyNow href={buyHref(visit.hostCode)} id="buy-bottom" />;
  return (
    <a href="#get-yours" className="sc-btn sc-buynow">
      {state === "soldout" ? "Join the waitlist" : "Reserve yours"}
    </a>
  );
}
