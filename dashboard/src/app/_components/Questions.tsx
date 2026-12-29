import { HowItWorks } from "./HowItWorks";
import { howSrc } from "./Site";
import { BOX_GRACE_HOURS, BOX_MAX_WAIT_DAYS, BOX_MIN_UNITS } from "@/lib/rules";

/** Short, true answers. Phones: iPhone 7 and later take splashes, but none are waterproof. */
const QUESTIONS: { q: string; a: string }[] = [
  { q: "does it fit my water gun?", a: "it straps onto pretty much any of them, little pistols to big soakers. use the one you have." },
  { q: "does it work with my case on?", a: "yep. leave your case on." },
  {
    q: "will my phone get wet?",
    a: "the water shoots away from it, so it might catch a few drops. iphones since the 7 are made to handle splashes, and so are most newer phones. they're not waterproof though, so don't dunk it, and be careful if yours is old or cracked.",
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
    a: `everyone orders on their own and pays $14.99. once ${BOX_MIN_UNITS} are in, there's ${BOX_GRACE_HOURS / 24} more days to join, then they all ship in one box to your host, who hand delivers yours. your order email has a code. give it to them once it's in your hand.`,
  },
  { q: "what if the box doesn't fill up?", a: `if ${BOX_MIN_UNITS} aren't in within ${BOX_MAX_WAIT_DAYS} days of the first order, you get all your money back.` },
  { q: "what if my host bails?", a: "you're paying us, not your host. if you don't get your mount, DM us and you get your money back." },
  { q: "school box or ship to me?", a: "the box is cheaper but you wait for it to fill. ship to me costs a little more and comes straight to your house." },
];

/** What people doubt before they buy. `how` puts the scope animation first (the home page); `order` adds shipping and help (the buy page); `box` the school box ones. */
export function Questions({ how = false, order = false, box = false }: { how?: boolean; order?: boolean; box?: boolean }) {
  const src = how ? howSrc() : null;
  return (
    <div className="sc-questions">
      {src && <HowItWorks src={src} />}
      <div className="sc-qa">
        {[...(box ? BOX_QUESTIONS : []), ...(order ? ORDER_QUESTIONS : []), ...QUESTIONS].map(({ q, a }) => (
          <details key={q} className="sc-qa__item">
            <summary>{q}</summary>
            <p>{a}</p>
          </details>
        ))}
      </div>
    </div>
  );
}
