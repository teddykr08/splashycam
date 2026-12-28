/**
 * Which host an order counts for. Pure, tested in attribution.test.ts.
 *
 * An order can point at a host two ways: the "host" cart attribute (their link)
 * and a host discount code typed at checkout. It always counts for at most one
 * host, once: the same host by both routes is one sale ("both"). If the link and
 * the code belong to different hosts, the link wins and the order is flagged
 * "host_conflict" for the owner to look at.
 */
export type AttributedBy = "link" | "code" | "both";

export interface Attribution {
  hostId: string | null;
  by: AttributedBy | null;
  flag: string | null;
}

export function attributeOrder(linkHostId: string | null, codeHostId: string | null): Attribution {
  if (linkHostId && codeHostId) {
    return linkHostId === codeHostId
      ? { hostId: linkHostId, by: "both", flag: null }
      : { hostId: linkHostId, by: "link", flag: "host_conflict" };
  }
  if (linkHostId) return { hostId: linkHostId, by: "link", flag: null };
  if (codeHostId) return { hostId: codeHostId, by: "code", flag: null };
  return { hostId: null, by: null, flag: null };
}

/** A rep's discount code takes this percent off each Ship to me unit (Shopify discount). */
export const HOST_CODE_OFF_PERCENT = 12.5;
/** The same discount in cents on a $19.99 unit, as Shopify rounds it (12.5% = $2.50). */
export const HOST_CODE_OFF_CENTS = 250;

/**
 * The scope mini-game's prize (public/play/scope-game.html shows the same code):
 * a shared Shopify code, 10% off. Never on top of a rep's code, which is worth more.
 */
export const GAME_CODE = "SCOPE10";
export const GAME_CODE_OFF_PERCENT = 10;
/** 10% of a $19.99 unit, rounded. */
export const GAME_CODE_OFF_CENTS = 200;

/**
 * A shared Shopify code, 12.5% off Ship to me. The site sends it for a rep whose
 * own code isn't in Shopify yet, so every new rep's link and code work right away.
 * The rep is still credited through the "host" cart attribute.
 */
export const REP_FALLBACK_CODE = "SPLASHREP";

/** What Shopify discount codes look like here: uppercase letters, digits, - and _. */
export const DISCOUNT_CODE = /^[A-Z0-9_-]{2,30}$/;

/** Codes as typed at checkout ("  lincoln-7kx ") → "LINCOLN-7KX"; junk dropped. */
export function normalizeDiscountCodes(codes: unknown[]): string[] {
  return [...new Set(codes.map((c) => String(c ?? "").trim().toUpperCase()).filter((c) => DISCOUNT_CODE.test(c)))];
}
