/**
 * Server-only: what "/" and "/buy" show for a visit. The store is one of
 * open (buy), sold out (waitlist = reservation form) or closed (reservations).
 * Wrapped in React cache() so the top and bottom "Buy now" on "/" share one
 * host lookup and one sold-out check per request.
 */
import { cache } from "react";
import type { Visit } from "@/app/_components/OrderForms";
import { boxesLive, hostCodesLive } from "./flags";
import { findHostByCode } from "./host-data";
import { checkSoldOut } from "./inventory";
import { boxClosesAt } from "./rules";
import { deliveryOptions, readStoreConfig } from "./store";

export type StoreState = "open" | "soldout" | "closed";

export const getStorefront = cache(async (rawHost: string | undefined): Promise<{ visit: Visit; state: StoreState }> => {
  let host = null;
  try {
    host = await findHostByCode(rawHost);
  } catch (error) {
    // The page still works without the host: Ship to me only, school typed in.
    console.error("[storefront host lookup]", error);
  }
  const live = boxesLive();
  const options = deliveryOptions(host, live);
  const visit: Visit = {
    hostCode: host?.code ?? null,
    school: host?.school ?? null,
    options,
    boxCloses: options.includes("box") ? (boxClosesAt(host!.game_starts_at)?.toISOString() ?? null) : null,
    // The rep's code rides along to checkout only while HOST_CODES is on, and only once
    // it exists in Shopify: otherwise the page would promise a price checkout doesn't give.
    discountCode: hostCodesLive() && host?.shopify_discount_id ? (host?.discount_code ?? null) : null,
  };

  const store = readStoreConfig(process.env, live);
  if (!store) return { visit, state: "closed" };
  return { visit, state: (await checkSoldOut(store)) ? "soldout" : "open" };
});

/** ?host= can arrive as a string or (repeated) an array; the first one counts. */
export function firstParam(v: string | string[] | undefined): string | undefined {
  return Array.isArray(v) ? v[0] : v;
}
