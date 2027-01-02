import Link from "next/link";
import { Suspense } from "react";
import { Clip, clipSrc, Footer, gameSrc, Logo, spin360 } from "./_components/Site";
import { LazyClip } from "./_components/LazyClip";
import { ReserveForm } from "./_components/OrderForms";
import { Questions } from "./_components/Questions";
import { Reveal } from "./_components/Reveal";
import { ScopeGame } from "./_components/ScopeGame";
import { Spin360 } from "./_components/Spin360";
import { StickyBuy } from "./_components/StickyBuy";
import { buyHref, DEPOP_PRICE_LINE, PRICE_LINE } from "@/lib/store";
import { firstParam, getStorefront } from "@/lib/storefront";

const BENEFITS: { title: string; text: string }[] = [
  { title: "aim through your phone", text: "it sits on top like a scope." },
  { title: "film hands free", text: "start recording on your phone before the round." },
  { title: "clips onto any water gun", text: "pistols, soakers, the big ones. snaps on in seconds." },
  { title: "top scope or side scope", text: "same mount, your call." },
  { title: "cheap", text: "on purpose." },
];

type SearchParams = PageProps<"/">["searchParams"];

// "/" is the whole store: one product. "Buy now" opens /buy (quantity + checkout).
// Sold out: the reservation form is the waitlist. Store closed (STORE_OPEN off):
// free reservations, and no prices anywhere. Reps sign up at /hosts.
export default function ProductPage({ searchParams }: PageProps<"/">) {
  const spin = spin360("auto");
  const clip = clipSrc();
  const game = gameSrc();
  return (
    <>
      <Link href="/hosts" className="sc-topbar">
        <strong>be the splashy cam rep at your school</strong> <span aria-hidden="true">→</span>
      </Link>
      <main>
        <section className="sc-section sc-hero sc-hero--sell">
          <div className="sc-heroGrid">
            <div className="sc-heroGrid__logo">
              <Logo />
            </div>
            <div className="sc-heroGrid__pitch">
              <h1 className="sc-title sc-pitch sc-heroGrid__headline">put a scope on your water gun.</h1>
              <p className="sc-text">your phone clips on top or on the side. film every elimination hands free.</p>
            </div>
            <div className="sc-heroGrid__visual">
              {spin ? (
                <Spin360 src={spin.src} poster={spin.poster} title="Splashy Cam on a water gun, 3D view" drag priority modes />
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

        <section className="sc-section sc-try" aria-label="Questions">
          <div className="sc-wrap">
            <Questions how />
          </div>
        </section>

        {game && (
          <section className="sc-section sc-try" id="try" aria-labelledby="try-title">
            <div className="sc-wrap sc-stack">
              <h2 className="sc-when" id="try-title">try the scope</h2>
              <p className="sc-text">get 60 points in 30 seconds and win 10% off.</p>
              <ScopeGame src={game} poster="/play/poster.webp" />
              <p className="sc-text sc-try__app">
                <strong>free iPhone app coming soon.</strong> line up your shot in scope or film handheld. no account needed.
              </p>
            </div>
          </section>
        )}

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
            <h2 className="sc-when">your next elimination, on camera.</h2>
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
function BuyNow({ href, id, price }: { href: string; id: string; price: string }) {
  return (
    <div className="sc-buy" id={id}>
      <Link href={href} className="sc-btn sc-buynow">
        Buy now
      </Link>
      <p className="sc-buy__price">{price}</p>
    </div>
  );
}

/** Reads ?host= per request: Buy now (open), the waitlist (sold out) or reservations (closed). */
async function TopCta({ searchParams }: { searchParams: SearchParams }) {
  const { visit, state } = await getStorefront(firstParam((await searchParams).host));
  if (state === "open") {
    const href = buyHref(visit.hostCode);
    const price = visit.depop ? DEPOP_PRICE_LINE : PRICE_LINE;
    return (
      <>
        <BuyNow href={href} id="buy-top" price={price} />
        <StickyBuy href={href} price={price} />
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
  if (state === "open") return <BuyNow href={buyHref(visit.hostCode)} id="buy-bottom" price={visit.depop ? DEPOP_PRICE_LINE : PRICE_LINE} />;
  return (
    <a href="#get-yours" className="sc-btn sc-buynow">
      {state === "soldout" ? "Join the waitlist" : "Reserve yours"}
    </a>
  );
}
