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

/** Host discount: percent off the Ship to me variant. */
export const HOST_CODE_PERCENT = 10;

/** What Shopify discount codes look like here: uppercase letters, digits, - and _. */
export const DISCOUNT_CODE = /^[A-Z0-9_-]{2,30}$/;

/**
 * A host's discount code: their Instagram handle in caps without dots
 * ("mvh.assassin.2027" → "MVHASSASSIN2027"), or their host code if they have no
 * handle. `suffix` is added when Shopify says the code is taken.
 */
export function discountCodeFor(host: { instagram: string | null; code: string }, suffix = ""): string {
  const base = (host.instagram ?? "").toUpperCase().replace(/[^A-Z0-9_]/g, "");
  const chosen = base.length >= 2 ? base : host.code.toUpperCase().replace(/[^A-Z0-9_-]/g, "");
  return chosen.slice(0, 30 - suffix.length) + suffix;
}

/** Codes as typed at checkout ("  lincoln-7kx ") → "LINCOLN-7KX"; junk dropped. */
export function normalizeDiscountCodes(codes: unknown[]): string[] {
  return [...new Set(codes.map((c) => String(c ?? "").trim().toUpperCase()).filter((c) => DISCOUNT_CODE.test(c)))];
}
