/**
 * What a buyer sees on their order page (/o/[key]). Pure, tested in
 * buyer-view.test.ts.
 */
import { boxState, shopDate, soloShipDate, type BuyerResponse, type Shipping } from "./rules";

export interface BuyerOrderRow {
  id: string;
  buyer_name: string;
  units: number;
  shipping: Shipping;
  status: string;
  pickup_code: string | null;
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
  | "handed_off" // host typed their code
  | "solo_preparing" // ship-to-me, not shipped yet
  | "solo_shipped";

export interface BuyerView {
  id: string;
  firstName: string;
  units: number;
  shipping: Shipping;
  stage: BuyerStage;
  pickupCode: string | null;
  /** Box filling: when it closes and ships (ISO), once it's full. Solo preparing: the ship date (YYYY-MM-DD). */
  shipsBy: string | null;
  /** Show the "got it?" yes/no buttons. */
  canConfirm: boolean;
  response: BuyerResponse;
}

const asResponse = (s: string): BuyerResponse => (s === "yes" || s === "no" ? s : "none");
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
    // Nobody marks these shipped, so it goes by the date we said it would.
    shipsBy = soloShipDate(new Date(order.created_at));
    stage = order.shipped_at || shopDate(now) > shipsBy ? "solo_shipped" : "solo_preparing";
    if (stage === "solo_shipped") shipsBy = null;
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
    // Not before it ships, so nobody can collect codes early. Gone once it's used.
    pickupCode: order.shipping === "box" && (stage === "box_on_the_way" || stage === "at_host") && order.buyer_response !== "yes" ? order.pickup_code : null,
    shipsBy,
    canConfirm: stage === "at_host" || stage === "handed_off" || stage === "solo_shipped",
    response: asResponse(order.buyer_response),
  };
}
