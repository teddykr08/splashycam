import { HowItWorks } from "./HowItWorks";
import { howSrc } from "./Site";
import { BOX_GRACE_HOURS, BOX_MAX_WAIT_DAYS, BOX_MIN_UNITS } from "@/lib/rules";

const QUESTIONS: { q: string; a: string }[] = [
  { q: "does it fit my water gun?", a: "it straps onto pretty much any of them, little pistols to big soakers. use the one you have." },
  { q: "does it work with my case on?", a: "yep. leave your case on." },
  {
    q: "will my phone get wet?",
    a: "yes. the mount doesn’t keep your phone dry. water resistance can wear off. keep your phone away from direct spray and never submerge it. if you can’t keep it dry, film from a safe distance instead.",
  },
  { q: "does it stay on?", a: "the strap holds the mount to the gun and the clamp tightens down on your phone. give it a shake before you start." },
  { q: "does the leg on the back come off?", a: "yep, it comes right off. you don't need it when your phone's on top." },
  { q: "why not just hold my phone?", a: "try pumping a water gun with one hand. this way both hands are free and you're already filming." },
  { q: "do i have to line it up every time?", a: "no. the free app starts with a preset. if you adjust it, it remembers." },
  { q: "do i need the app?", a: "no, your normal camera works. the app adds the crosshair and it's free. it's coming soon." },
];

const ORDER_QUESTIONS = [
  { q: "when does it ship?", a: "we send it out in 1-2 business days, free." },
  { q: "what if something's wrong with my order?", a: "DM @splashycam.shop or email splashycam.shop@gmail.com with your order number. if it showed up broken, send a pic." },
];

/** Only while the rep's school box is open. The rules live in lib/rules.ts. */
const BOX_QUESTIONS = [
  {
    q: "how does the school box work?",
    a: `everyone orders on their own and pays $14.99. once ${BOX_MIN_UNITS} are in, there's ${BOX_GRACE_HOURS / 24} more days to join, then they all ship in one box to your host, who hand delivers yours.`,
  },
  { q: "what if the box doesn't fill up?", a: `if ${BOX_MIN_UNITS} aren't in within ${BOX_MAX_WAIT_DAYS} days of the first order, you get all your money back.` },
  { q: "what if my host bails?", a: "you're paying us, not your host. if you don't get your mount, DM us and you get your money back." },
  { q: "school box or ship to me?", a: "the box is cheaper but you wait for it to fill. ship to me costs a little more and comes straight to your house." },
];

/** Only while our Depop listing is up. */
const DEPOP_QUESTIONS = [
  { q: "depop or here?", a: "same mount, same people. depop is cheaper because their shipping costs less. buy it here if you don't have depop." },
];

/** What people doubt before they buy. `how` puts the scope animation first (the home page); `order` adds shipping and help (the buy page); `box` the school box ones; `depop` which way to buy. */
export function Questions({ how = false, order = false, box = false, depop = false }: { how?: boolean; order?: boolean; box?: boolean; depop?: boolean }) {
  const src = how ? howSrc() : null;
  return (
    <div className="sc-questions">
      {src && <HowItWorks src={src} />}
      <div className="sc-qa">
        {[...(depop ? DEPOP_QUESTIONS : []), ...(box ? BOX_QUESTIONS : []), ...(order ? ORDER_QUESTIONS : []), ...QUESTIONS].map(({ q, a }) => (
          <details key={q} className="sc-qa__item">
            <summary>{q}</summary>
            <p>{a}</p>
          </details>
        ))}
      </div>
    </div>
  );
}
