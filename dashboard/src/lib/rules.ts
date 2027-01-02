/**
 * Every Splashy Cam business rule, as pure functions. No database, no clock, no I/O:
 * callers pass in the facts (and `now`) and get back a number or a decision.
 * The webhooks, the hourly cron and the dashboards all go through these.
 *
 * Money is integer cents.
 *
 * How it works (prices updated 2027-01-02):
 * - Depop listing $9.99 (the main way to buy, depop.ts) or "Ship to me" from us,
 *   $14.99 with free shipping. Everyone pays the same: a rep's code only gives
 *   the rep credit, it takes nothing off.
 * - School boxes are paused (flags.boxesLive). Their rules below still work.
 * - Host cut: $2 per mount on Depop or from us, only on orders with a host.
 *   It's owed only once someone says the buyer got it (settle.ts).
 * - Boxes: the owner turns one on per rep, the rep says yes with an address. The
 *   3rd mount fills it, which starts a 48h countdown for latecomers, then it
 *   ships. Never filled within 10 days: everyone's refunded (by hand in Shopify).
 * - Solo orders ship the next business day (US Pacific).
 * - Payouts are weekly (Venmo), weeks starting Monday, US Pacific.
 * - No pot. No "ship mine alone" checkbox (anyone in a hurry picks Ship to me).
 */

// ---------------------------------------------------------------- prices

/** box: paused. Needs a new price here and in Shopify (still $14.99 there) before it comes back. */
export const UNIT_PRICE_CENTS = { box: 1499, alone: 1499 } as const;
export const DEPOP_PRICE_CENTS = 999;
/** box: only matters once boxes are back. */
export const HOST_CUT_CENTS = { box: 500, alone: 200 } as const;

/** What the buyer picked (the variant). */
export type Delivery = "box" | "alone";
/** How the order actually ships (a box order with no host ships alone). */
export type Shipping = "box" | "alone";

/** Expected order price: quantity × unit price. */
export function orderPriceCents(units: number, delivery: Delivery): number {
  assertUnits(units);
  return units * UNIT_PRICE_CENTS[delivery];
}

/**
 * How a new order should be recorded. A "School box" order that can't join a
 * box ships alone and is flagged for the owner (the buyer paid the box price):
 * - no host → "box_without_host"
 * - the host has boxes turned off (boxes_enabled = false) → "box_host_no_boxes";
 *   that host earns the solo cut.
 */
export function classifyOrder(
  delivery: Delivery,
  hasHost: boolean,
  hostBoxesEnabled = true,
  boxesLive = true,
): { shipping: Shipping; flag: string | null } {
  if (delivery === "box" && !boxesLive) return { shipping: "alone", flag: "boxes_not_live" };
  if (delivery === "box" && !hasHost) return { shipping: "alone", flag: "box_without_host" };
  if (delivery === "box" && !hostBoxesEnabled) return { shipping: "alone", flag: "box_host_no_boxes" };
  return { shipping: delivery, flag: null };
}

/**
 * Host cut for an order: HOST_CUT_CENTS per unit, 0 without a host.
 * Based on how it ships: a box order with no host has no host, so 0 anyway.
 * This is the amount that becomes owed once the units are delivered.
 */
export function hostCutCents(units: number, shipping: Shipping, hasHost: boolean): number {
  assertUnits(units);
  return hasHost ? units * HOST_CUT_CENTS[shipping] : 0;
}


// ---------------------------------------------------------------- box timing

const HOUR_MS = 60 * 60 * 1000;
const DAY_MS = 24 * HOUR_MS;

/** Mounts (not orders) that fill a box. */
export const BOX_MIN_UNITS = 3;
/** Once it's full, how long latecomers can still join before it closes and ships. */
export const BOX_GRACE_HOURS = 48;
/** A box that never fills: everyone gets refunded this many days after its first order. */
export const BOX_MAX_WAIT_DAYS = 10;

export interface BoxFacts {
  /** When the box's first order arrived (boxes.opened_at). */
  openedAt: Date;
  /** When it reached BOX_MIN_UNITS (boxes.filled_at), if it has. */
  filledAt: Date | null;
}

export type BoxState =
  /** Under 3: collecting. `at` = when it gives up and people get refunded. */
  | { stage: "filling"; at: Date }
  /** 3 or more: still taking orders until `at`. */
  | { stage: "closing"; at: Date }
  /** The 48 hours are up: ready for the owner to ship. */
  | { stage: "closed"; at: Date }
  /** Never filled: the owner refunds it. */
  | { stage: "refund"; at: Date };

/** Where an open box is. What moves it is filling up, not a date. */
export function boxState(box: BoxFacts, now: Date): BoxState {
  if (box.filledAt) {
    const at = new Date(box.filledAt.getTime() + BOX_GRACE_HOURS * HOUR_MS);
    return { stage: now < at ? "closing" : "closed", at };
  }
  const at = new Date(box.openedAt.getTime() + BOX_MAX_WAIT_DAYS * DAY_MS);
  return { stage: now < at ? "filling" : "refund", at };
}

/** A rep's box shows to buyers once the owner turned it on and the rep said yes with an address. */
export function boxReady(host: { boxes_enabled: boolean; ship_to: unknown }): boolean {
  return host.boxes_enabled && host.ship_to != null;
}

/** ...and only while the current box (if one is open) still takes orders. */
export function boxTakesOrders(box: BoxFacts | null, now: Date): boolean {
  if (!box) return true;
  const { stage } = boxState(box, now);
  return stage === "filling" || stage === "closing";
}

// ---------------------------------------------------------------- solo shipping

/** The shop's time zone for "business day" and payout weeks: US Pacific. */
export const SHOP_TIME_ZONE = "America/Los_Angeles";

/** The calendar date (YYYY-MM-DD) of an instant in the shop's time zone. */
export function shopDate(at: Date, timeZone = SHOP_TIME_ZONE): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(at);
}

function addDays(ymd: string, days: number): string {
  const d = new Date(`${ymd}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

/** Solo orders ship the next business day (Mon–Fri) after the order date. Holidays aren't skipped. */
export function soloShipDate(orderedAt: Date, timeZone = SHOP_TIME_ZONE): string {
  let day = addDays(shopDate(orderedAt, timeZone), 1);
  while ([0, 6].includes(new Date(`${day}T12:00:00Z`).getUTCDay())) day = addDays(day, 1);
  return day;
}

/** Letters and numbers for host codes: no I, L, O, U, so they're easy to read aloud and type. */
export const CODE_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

export type BuyerResponse = "yes" | "no" | "none";

// ---------------------------------------------------------------- payouts

/** The Monday (YYYY-MM-DD, shop time zone) of the payout week an instant falls in. */
export function payoutWeekStart(at: Date, timeZone = SHOP_TIME_ZONE): string {
  const day = shopDate(at, timeZone);
  const dow = new Date(`${day}T12:00:00Z`).getUTCDay(); // 0 = Sunday
  return addDays(day, -((dow + 6) % 7));
}

// ---------------------------------------------------------------- helpers

function assertUnits(units: number) {
  if (!Number.isInteger(units) || units < 1) throw new RangeError(`An order has at least 1 unit, got ${units}`);
}
