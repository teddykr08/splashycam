/**
 * Did the mount get to the buyer, and is the rep owed for it? Pure.
 *
 * Nothing counts on silence (Teddy, 2026-12-29). Someone has to say so: the
 * buyer (their code at the handoff, or "got it" on their order page), the rep
 * (marking a name when there's no code), or us in /admin.
 */
export interface SettleRow {
  shipping: "box" | "alone";
  handed_off_at: string | null;
  buyer_response: string;
  flag: string | null;
}

export type Settled =
  | "code" // buyer read their code to the rep
  | "buyer_yes" // buyer tapped "got it"
  | "us" // we checked and counted it
  | "rep_only" // rep says they gave it, no code
  | "rep_no" // rep says they didn't
  | "buyer_no" // buyer says they never got it
  | "disputed" // buyer says no, but their code was typed
  | "waiting";

/** Flags on orders.flag (comma-separated). */
export const NO_CODE = "no_code";
export const NOT_GIVEN = "not_given";
export const COUNTED = "counted_by_us";
export const LOCKED_FLAG = "handoff_locked";

const listOf = (flags: string | null) => (flags ?? "").split(",").filter(Boolean);
export const hasFlag = (flags: string | null, flag: string) => listOf(flags).includes(flag);
/** The flag list with some added and some taken off; null when empty. */
export function editFlags(flags: string | null, add: string[], remove: string[] = []): string | null {
  const next = [...new Set([...listOf(flags).filter((f) => !remove.includes(f)), ...add])];
  return next.length ? next.join(",") : null;
}

export function settle(o: SettleRow): { state: Settled; owed: boolean } {
  const codeTyped = o.shipping === "box" && !!o.handed_off_at && !hasFlag(o.flag, NO_CODE) && !hasFlag(o.flag, COUNTED);
  if (hasFlag(o.flag, COUNTED)) return { state: "us", owed: true };
  if (o.buyer_response === "no") return codeTyped ? { state: "disputed", owed: true } : { state: "buyer_no", owed: false };
  if (codeTyped) return { state: "code", owed: true };
  if (o.buyer_response === "yes") return { state: "buyer_yes", owed: true };
  if (hasFlag(o.flag, NOT_GIVEN)) return { state: "rep_no", owed: false };
  if (o.shipping === "box" && o.handed_off_at) return { state: "rep_only", owed: true };
  return { state: "waiting", owed: false };
}
