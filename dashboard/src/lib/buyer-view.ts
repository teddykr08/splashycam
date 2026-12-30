/**
 * What a buyer sees on their order page (/o/[key]). Pure, tested in
 * buyer-view.test.ts.
 */
import { daysAfter, MAIL_ASK_DAYS, MAIL_COUNT_DAYS } from "./settle";
import { boxState, shopDate, soloShipDate, type Shipping } from "./rules";

export interface BuyerOrderRow {
  id: string;
  buyer_name: string;
  units: number;
  shipping: Shipping;
  status: string;
  handed_off_at: string | null;
  buyer_response: string;
  shipped_at: string | null;
  created_at: string;
}

export interface BuyerBoxRow {
  status: string;
  opened_at: string;
  filled_at: string | null;
  shipped_at: string | null;
  delivered_at: string | null;
}

export type BuyerStage =
  | "cancelled"
  | "box_filling" // box still collecting orders
  | "box_on_the_way" // box shipped to the host
  | "at_host" // box arrived, ready for pickup
  | "handed_off" // the rep marked them
  | "solo_preparing" // ship-to-me, not shipped yet
  | "solo_shipped";

export interface BuyerView {
  id: string;
  firstName: string;
  units: number;
  shipping: Shipping;
  stage: BuyerStage;
  /** Box filling: when it closes and ships (ISO), once it's full. Solo preparing: the ship date (YYYY-MM-DD). */
  shipsBy: string | null;
  /** Mailed orders: when it counts as delivered unless they say no (ISO). */
  countsOn: string | null;
  /** Show yes / no. Before that there's nothing to say no to. */
  canConfirm: boolean;
  /** Starts as yes. */
  response: "yes" | "no";
}

const firstName = (name: string | null | undefined) => (name ?? "").trim().split(/\s+/)[0] || null;

export function buildBuyerView(
  order: BuyerOrderRow,
  box: BuyerBoxRow | null,
  now: Date,
): BuyerView {
  let stage: BuyerStage;
  let shipsBy: string | null = null;

  if (order.status === "cancelled") stage = "cancelled";
  else if (order.shipping === "alone") {
    stage = order.shipped_at ? "solo_shipped" : "solo_preparing";
    const due = soloShipDate(new Date(order.created_at));
    if (stage === "solo_preparing" && shopDate(now) <= due) shipsBy = due; // no date once it's late
  } else if (order.handed_off_at) stage = "handed_off";
  else if (box?.delivered_at) stage = "at_host";
  else if (box && (box.status === "shipped" || box.shipped_at)) stage = "box_on_the_way";
  else {
    stage = "box_filling";
    // Only a full box has a date: 48h after it filled.
    if (box?.filled_at) {
      shipsBy = boxState({ openedAt: new Date(box.opened_at), filledAt: new Date(box.filled_at) }, now).at.toISOString();
    }
  }

  return {
    id: order.id,
    firstName: firstName(order.buyer_name) ?? "there",
    units: order.units,
    shipping: order.shipping,
    stage,
    shipsBy,
    countsOn: order.shipping === "alone" && order.shipped_at ? daysAfter(order.shipped_at, MAIL_COUNT_DAYS).toISOString() : null,
    canConfirm: stage === "handed_off" || (order.shipping === "alone" && stage === "solo_shipped" && now >= daysAfter(order.shipped_at!, MAIL_ASK_DAYS)),
    response: order.buyer_response === "no" ? "no" : "yes",
  };
}
