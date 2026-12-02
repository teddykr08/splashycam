/**
 * Feature flags read from env vars. Server only (client components get the
 * result as props).
 */

/**
 * School boxes. Off for launch: only Ship to me is offered anywhere, School box
 * orders that slip through ship alone (flag "boxes_not_live"), and box copy is
 * hidden. All the box code stays in place; set BOXES_LIVE=true to bring it back.
 */
export function boxesLive(env: Record<string, string | undefined> = process.env): boolean {
  return env.BOXES_LIVE?.trim().toLowerCase() === "true";
}

/**
 * Host discount codes. Off until launch: no codes are created in /admin and none
 * show on host dashboards. Orders that do use a stored host code still count for
 * that host (a code that exists in Shopify should never stop crediting its host).
 */
export function hostCodesLive(env: Record<string, string | undefined> = process.env): boolean {
  return env.HOST_CODES?.trim().toLowerCase() === "true";
}
