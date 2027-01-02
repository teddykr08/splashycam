/**
 * Feature flags read from env vars. Server only (client components get the
 * result as props).
 */

/**
 * School boxes. Paused since 2027-01-02: the Depop price made them pointless.
 * SHOW_BOXES=true brings them back (fix the box price in rules.ts and Shopify first).
 */
export function boxesLive(env: Record<string, string | undefined> = process.env): boolean {
  return env.SHOW_BOXES?.trim().toLowerCase() === "true";
}

/**
 * Whether a rep's code takes money off at Shopify's checkout. Off since
 * 2027-01-02: everyone pays the low price and the code only credits the rep, so
 * no Shopify discounts are made for new reps and the site doesn't send one.
 */
export function repDiscountsLive(env: Record<string, string | undefined> = process.env): boolean {
  return env.REP_DISCOUNTS?.trim().toLowerCase() === "true";
}

/**
 * Host discount codes. Off until launch: no codes are created in /admin and none
 * show on host dashboards. Orders that do use a stored host code still count for
 * that host (a code that exists in Shopify should never stop crediting its host).
 */
export function hostCodesLive(env: Record<string, string | undefined> = process.env): boolean {
  return env.HOST_CODES?.trim().toLowerCase() === "true";
}
