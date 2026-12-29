/**
 * Did the mount get to the buyer, and is the rep owed for it? Pure.
 *
 * The buyer's answer starts as yes (Teddy, 2026-12-29), and they can flip it on
 * their order page as often as they like. What starts the yes:
 * - School box: the rep marking that person. The rep has to mark everyone.
 * - Mailed: MAIL_COUNT_DAYS after the order.
 * We can overrule a no in /admin.
 */
export interface SettleRow {
  shipping: "box" | "alone";
  handed_off_at: string | null;
  buyer_response: string;
  flag: string | null;
  created_at: string;
}

export type Settled =
  | "yes" // they got it
  | "us" // the buyer said no, we checked and counted it
  | "rep_no" // the rep says they didn't give it to them
  | "buyer_no" // the buyer says they never got it
  | "waiting";

const DAY_MS = 24 * 60 * 60 * 1000;
/** A mailed order counts as delivered this long after it was placed. */
export const MAIL_COUNT_DAYS = 10;
/** Too early to ask about a mailed order before this. */
export const MAIL_ASK_DAYS = 5;
export const daysAfter = (iso: string, days: number) => new Date(new Date(iso).getTime() + days * DAY_MS);

/** Flags on orders.flag (comma-separated). */
export const NOT_GIVEN = "not_given";
export const COUNTED = "counted_by_us";

const listOf = (flags: string | null) => (flags ?? "").split(",").filter(Boolean);
export const hasFlag = (flags: string | null, flag: string) => listOf(flags).includes(flag);
/** The flag list with some added and some taken off; null when empty. */
export function editFlags(flags: string | null, add: string[], remove: string[] = []): string | null {
  const next = [...new Set([...listOf(flags).filter((f) => !remove.includes(f)), ...add])];
  return next.length ? next.join(",") : null;
}

export function settle(o: SettleRow, now = new Date()): { state: Settled; owed: boolean } {
  if (o.buyer_response === "no") return hasFlag(o.flag, COUNTED) ? { state: "us", owed: true } : { state: "buyer_no", owed: false };
  if (o.shipping === "box") {
    if (o.handed_off_at) return { state: "yes", owed: true };
    return { state: hasFlag(o.flag, NOT_GIVEN) ? "rep_no" : "waiting", owed: false };
  }
  return now >= daysAfter(o.created_at, MAIL_COUNT_DAYS) ? { state: "yes", owed: true } : { state: "waiting", owed: false };
}
