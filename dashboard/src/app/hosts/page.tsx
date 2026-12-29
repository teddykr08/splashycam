import type { Metadata } from "next";
import { Clip, Footer, INSTAGRAM, Logo } from "../_components/Site";
import { RepSignup } from "../_components/RepSignup";

// /hosts is the public rep signup (the URL stays /hosts; the word on the page is "rep").
// Signing up is instant (RepSignup): pick a code, get your link, code and dashboard.
const TITLE = "Be the Splashy Cam rep at your school";
const DESCRIPTION = "Run your school's Senior Assassin game? Get a cut of every sale you bring in. Free to join.";
export const metadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  openGraph: { type: "website", siteName: "Splashy Cam", url: "/hosts", title: TITLE, description: DESCRIPTION },
  twitter: { card: "summary_large_image", title: TITLE, description: DESCRIPTION },
};

const STEPS = [
  { title: "pick your code", text: "takes ten seconds." },
  { title: "share your code and link", text: "your people get 12.5% off." },
  { title: "earn 12.5%", text: "on every one they buy." },
];

const FAQ: { q: string; a: string }[] = [
  { q: "is this a scam?", a: "no. it's free, you never pay or buy anything. you just share a link." },
  { q: "does it cost anything?", a: "nothing, ever." },
  {
    q: "what do i actually do?",
    a: "share your link with your players however you want (story, post, group chat). how much you share is up to you.",
  },
  { q: "how do i get paid?", a: "you get 12.5% of every one sold through your code or link. each one counts once we know they got it. your page shows what you've earned, and we send it on venmo every week. you have to be 18 to get paid, so if you're not, team up with a friend who is." },
  {
    q: "what's a school box?",
    a: "your players pay $14.99 instead of $19.99 and you earn $5 each instead of $2.50. once 3 people are in, we ship them all to you in one box, free, and you hand them out. you mark each person on your page when you give it to them, and that's your $5. make your code first, then DM us and we'll turn it on.",
  },
  { q: "is it out yet?", a: "yes, your people can order now." },
  { q: "our game already started, can i still join?", a: "yes." },
];

export default function HostsPage() {
  return (
    <>
      <main>
        <section className="sc-section sc-hosts">
          <div className="sc-wrap sc-stack">
            <Logo href="/" />

            <ul className="sc-trust" aria-label="About Splashy Cam">
              <li>
                <a href={`https://www.instagram.com/${INSTAGRAM}/`} target="_blank" rel="noopener noreferrer">
                  {`@${INSTAGRAM}`}
                </a>
              </li>
              <li>free to join · no cost ever</li>
            </ul>

            <h1 className="sc-title sc-pitch">Run your school&apos;s Senior Assassin game?</h1>
            <p className="sc-hosts__sub">Be the Splashy Cam rep at your school.</p>
            <p className="sc-text sc-hosts__lead">
              You&apos;re the most direct line to your players. Get a cut of every sale you bring in, plus more ways to earn
              down the line. You get out of it as much as you put in.
            </p>
            <a className="sc-btn sc-hosts__jump" href="#signup">
              Get my code <span aria-hidden="true">↓</span>
            </a>

            <Clip small />

            <section className="sc-steps" aria-labelledby="how-title">
              <h2 className="sc-steps__title" id="how-title">
                how it works
              </h2>
              <ol className="sc-steps__list">
                {STEPS.map((step, i) => (
                  <li key={step.title} className="sc-steps__item">
                    <span className="sc-steps__num" aria-hidden="true">
                      {i + 1}
                    </span>
                    <span>
                      <strong>{step.title}</strong> {step.text}
                    </span>
                  </li>
                ))}
              </ol>
            </section>

            <div className="sc-card sc-hosts__card" id="signup">
              <RepSignup />
            </div>

            <section className="sc-faq" aria-labelledby="faq-title">
              <h2 className="sc-faq__title" id="faq-title">
                questions
              </h2>
              {FAQ.map(({ q, a }) => (
                <details key={q} className="sc-faq__item">
                  <summary>{q}</summary>
                  <p>{a}</p>
                </details>
              ))}
            </section>
          </div>
        </section>
      </main>
      <Footer />
    </>
  );
}
