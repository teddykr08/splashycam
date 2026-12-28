/**
 * Feature flags read from env vars. Server only (client components get the
 * result as props).
 */

/**
 * School boxes. On since 2026-12-28, but a box still only shows for a rep whose
 * box is turned on in /admin. HIDE_BOXES=true hides every box. (The old BOXES_LIVE
 * setting from before launch is ignored.)
 */
export function boxesLive(env: Record<string, string | undefined> = process.env): boolean {
  return env.HIDE_BOXES?.trim().toLowerCase() !== "true";
}

/**
 * Host discount codes. Off until launch: no codes are created in /admin and none
 * show on host dashboards. Orders that do use a stored host code still count for
 * that host (a code that exists in Shopify should never stop crediting its host).
 */
export function hostCodesLive(env: Record<string, string | undefined> = process.env): boolean {
  return env.HOST_CODES?.trim().toLowerCase() === "true";
}
