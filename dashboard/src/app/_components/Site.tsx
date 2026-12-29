import { existsSync } from "node:fs";
import path from "node:path";
import Link from "next/link";

// Files in dashboard/public/. Until they exist, labeled placeholders show.
export const CLIP = "launch-clip.mp4"; // tall 9:16 works best; plays muted on a loop
// Header logo: logo.webp (small, 192px) if present, else logo.png, else logo.jpg, else a placeholder.
export const LOGO_FILES = ["logo.webp", "logo.png", "logo.jpg"] as const;
export const INSTAGRAM = "splashycam.shop";
// The 360 viewers and their assets live in dashboard/public/360/. Until they're
// there, the pages fall back to the clip.
export const SPIN_FILES = { auto: "360/splashycam_scope.html", drag: "360/splashycam_scope.html" } as const;
// Still frame shown until the 360 has loaded (and on slow connections).
const SPIN_POSTERS = ["360/scope.webp", "360/poster.webp", "360/poster.jpg", "360/poster.png"];

const inPublic = (file: string) => existsSync(path.join(process.cwd(), "public", file));

export function Logo({ href }: { href?: string }) {
  const logo = LOGO_FILES.find(inPublic);
  const img = logo ? (
    // A plain img keeps any logo size/format working without config.
    // eslint-disable-next-line @next/next/no-img-element
    <img src={`/${logo}`} alt="Splashy Cam" className="sc-logo__img" />
  ) : (
    <Placeholder label="Your logo" hint="dashboard/public/logo.png" />
  );
  return (
    <div className="sc-logo">
      {href ? (
        <Link href={href} aria-label="Splashy Cam home">
          {img}
        </Link>
      ) : (
        img
      )}
    </div>
  );
}

/** "/launch-clip.mp4", or null until it's in public/. */
export const clipSrc = () => (inPublic(CLIP) ? `/${CLIP}` : null);

/** The scope mini-game (ScopeGame), or null while its file isn't in public/play/. */
export const gameSrc = () => (inPublic("play/scope-game.html") ? "/play/scope-game.html" : null);

/** The "how it works" animation (HowItWorks), or null while its file isn't in public/play/. */
export const howSrc = () => (inPublic("play/how-it-works.html") ? "/play/how-it-works.html" : null);

/** The 360 viewer to embed, or null while its file isn't in public/360/. */
export function spin360(kind: keyof typeof SPIN_FILES): { src: string; poster: string | null } | null {
  if (!inPublic(SPIN_FILES[kind])) return null;
  const poster = kind === "drag" ? "360/tour.webp" : SPIN_POSTERS.find(inPublic);
  return { src: `/${SPIN_FILES[kind]}`, poster: poster ? `/${poster}` : null };
}

export function Clip({ small = false }: { small?: boolean }) {
  return (
    <div className={`sc-card sc-clip${small ? " sc-clip--small" : ""}`}>
      {inPublic(CLIP) ? (
        <video src={`/${CLIP}`} autoPlay loop muted playsInline preload="metadata" aria-label="Splashy Cam in action" />
      ) : (
        <Placeholder label="Your clip" hint={`dashboard/public/${CLIP}`} />
      )}
    </div>
  );
}

export function Footer() {
  return (
    <footer className="sc-footer">
      <a className="sc-footer__ig" href={`https://www.instagram.com/${INSTAGRAM}/`} target="_blank" rel="noopener noreferrer">
        <svg aria-hidden="true" width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
          <rect x="3" y="3" width="18" height="18" rx="5" />
          <circle cx="12" cy="12" r="4" />
          <circle cx="17.5" cy="6.5" r="1" fill="currentColor" stroke="none" />
        </svg>
        <span>{`@${INSTAGRAM}`}</span>
      </a>
      <nav className="sc-footer__nav" aria-label="Site">
        <Link href="/">home</Link>
        <span aria-hidden="true">·</span>
        <Link href="/hosts">become a rep</Link>
        <span aria-hidden="true">·</span>
        {/* eslint-disable-next-line @next/next/no-html-link-for-pages -- standalone HTML route handler */}
        <a href="/support">app support</a>
        <span aria-hidden="true">·</span>
        {/* eslint-disable-next-line @next/next/no-html-link-for-pages -- standalone HTML route handler */}
        <a href="/privacy">app privacy</a>
      </nav>
      <p className="sc-footer__copy">&copy; 2026 Splashy Cam</p>
    </footer>
  );
}

function Placeholder({ label, hint }: { label: string; hint: string }) {
  return (
    <div className="sc-placeholder" role="img" aria-label={`${label} (placeholder)`}>
      <span>
        {label}
        <small>{hint}</small>
      </span>
    </div>
  );
}
