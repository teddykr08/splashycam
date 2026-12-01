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
