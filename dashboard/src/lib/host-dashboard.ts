/**
 * What a host sees on their private dashboard (/h/[token]), computed from their
 * own rows. Pure (no database), tested in host-dashboard.test.ts.
 */
import { boxState, unitStatus, type BoxState, type BuyerResponse, type Shipping } from "./rules";

export interface HostOrderRow {
  id: string;
  buyer_name: string;
  units: number;
  shipping: Shipping;
  status: string;
  box_id: string | null;
  pickup_code: string | null;
  handed_off_at: string | null;
  handoff_locked_at: string | null;
  buyer_response: string;
  host_cut_cents: number | null;
  shipped_at: string | null;
  created_at: string;
}

export interface HostBoxRow {
  id: string;
  status: string;
  opened_at: string;
  filled_at: string | null;
  delivered_at: string | null;
}

export interface HostPayoutRow {
  amount_cents: number;
  paid_at: string | null;
}

export interface HostOrderView {
  id: string;
  buyerName: string;
  units: number;
  shipping: Shipping;
  /** Box orders still waiting for the host to type the buyer's code. */
  needsHandoff: boolean;
  /** Too many wrong codes: locked until the owner clears it. */
  locked: boolean;
  handedOff: boolean;
  /** Their box got to the rep, so they can hand it out. */
  boxArrived: boolean;
  owed: boolean;
  createdAt: string;
}

export interface HostDashboard {
  /** Host cut on delivered units (owed or already paid). */
  earnedCents: number;
  paidCents: number;
  /** Host cut on units not delivered yet. */
  pendingCents: number;
  /** The box collecting orders now, if it has any. */
  openBox: null | { units: number; stage: BoxState["stage"]; at: string };
  /** Shipped boxes with something left to hand out, newest first. */
  incoming: { id: string; units: number; arrived: boolean }[];
  orders: HostOrderView[];
}

const asDate = (s: string | null) => (s ? new Date(s) : null);
const asResponse = (s: string): BuyerResponse => (s === "yes" || s === "no" ? s : "none");

export function buildHostDashboard(
  orders: HostOrderRow[],
  boxes: HostBoxRow[],
  payouts: HostPayoutRow[],
  now: Date,
): HostDashboard {
  const boxById = new Map(boxes.map((b) => [b.id, b]));
  const live = orders.filter((o) => o.status !== "cancelled");

  let earnedCents = 0;
  let pendingCents = 0;
  const views: HostOrderView[] = live.map((o) => {
    const box = o.box_id ? boxById.get(o.box_id) : undefined;
    const { owed } = unitStatus(
      {
        shipping: o.shipping,
        handedOffAt: asDate(o.handed_off_at),
        buyerResponse: asResponse(o.buyer_response),
        boxDeliveredAt: asDate(box?.delivered_at ?? null),
        shippedAt: asDate(o.shipped_at),
      },
      now,
    );
    const cut = o.host_cut_cents ?? 0;
    if (owed) earnedCents += cut;
    else pendingCents += cut;
    return {
      id: o.id,
      buyerName: o.buyer_name,
      units: o.units,
      shipping: o.shipping,
      needsHandoff: o.shipping === "box" && !!o.pickup_code && !o.handed_off_at && !o.handoff_locked_at,
      locked: !o.handed_off_at && !!o.handoff_locked_at,
      handedOff: !!o.handed_off_at,
      boxArrived: !!box?.delivered_at,
      owed,
      createdAt: o.created_at,
    };
  });

  // Newest first, but orders waiting for a handoff on top.
  views.sort((a, b) => Number(b.needsHandoff) - Number(a.needsHandoff) || b.createdAt.localeCompare(a.createdAt));

  const open = boxes.find((b) => b.status === "open");
  let openBox: HostDashboard["openBox"] = null;
  const unitsIn = (boxId: string) => live.filter((o) => o.box_id === boxId && o.shipping === "box").reduce((n, o) => n + o.units, 0);
  if (open && unitsIn(open.id) > 0) {
    const state = boxState({ openedAt: new Date(open.opened_at), filledAt: asDate(open.filled_at) }, now);
    openBox = { units: unitsIn(open.id), stage: state.stage, at: state.at.toISOString() };
  }
  const incoming = boxes
    .filter((b) => b.status === "shipped" && live.some((o) => o.box_id === b.id && !o.handed_off_at))
    .sort((a, b) => b.opened_at.localeCompare(a.opened_at))
    .map((b) => ({ id: b.id, units: unitsIn(b.id), arrived: !!b.delivered_at }));

  const paidCents = payouts.filter((p) => p.paid_at).reduce((sum, p) => sum + p.amount_cents, 0);
  return { earnedCents, paidCents, pendingCents, openBox, incoming, orders: views };
}

/** "$12.50" */
export function dollars(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`;
}
