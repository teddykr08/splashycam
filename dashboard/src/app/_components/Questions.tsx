import { HowItWorks } from "./HowItWorks";
import { howSrc } from "./Site";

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

/** What people doubt before they buy. `how` puts the scope animation first (the home page). */
export function Questions({ how = false }: { how?: boolean }) {
  const src = how ? howSrc() : null;
  return (
    <div className="sc-questions">
      {src && <HowItWorks src={src} />}
      <div className="sc-qa">
        {QUESTIONS.map(({ q, a }) => (
          <details key={q} className="sc-qa__item">
            <summary>{q}</summary>
            <p>{a}</p>
          </details>
        ))}
      </div>
    </div>
  );
}
