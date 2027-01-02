/**
 * Server-only: what "/" and "/buy" show for a visit. The store is one of
 * open (buy), sold out (waitlist = reservation form) or closed (reservations).
 * Wrapped in React cache() so the top and bottom "Buy now" on "/" share one
 * host lookup and one sold-out check per request.
 */
import { cache } from "react";
import type { Visit } from "@/app/_components/OrderForms";
import { loadDepopLink } from "./depop";
import { boxesLive, hostCodesLive } from "./flags";
import { findHostByCode, findHostByRepCode } from "./host-data";
import { checkSoldOut } from "./inventory";
import { loadBoxProgress, type BoxProgress } from "./school-box";
import { createAdminClient } from "./supabase/admin";
import { deliveryOptions, readStoreConfig } from "./store";

export type StoreState = "open" | "soldout" | "closed";

export const getStorefront = cache(async (rawHost: string | undefined, rawCode?: string): Promise<{ visit: Visit; state: StoreState }> => {
  let host = null;
  try {
    host = (await findHostByRepCode(rawCode)) ?? (await findHostByCode(rawHost));
  } catch (error) {
    // The page still works without the host: Ship to me only, school typed in.
    console.error("[storefront host lookup]", error);
  }
  const live = boxesLive();
  let box: BoxProgress | null = null;
  try {
    if (live && host) box = await loadBoxProgress(createAdminClient(), host);
  } catch (error) {
    console.error("[storefront box]", error); // Ship to me still works
  }
  let depop = false;
  try {
    depop = (await loadDepopLink(createAdminClient())) !== null;
  } catch (error) {
    console.error("[storefront depop]", error); // buying from us still works
  }
  const visit: Visit = {
    depop,
    hostCode: host?.code ?? null,
    school: host?.school ?? null,
    options: deliveryOptions(box !== null, live),
    box,
    // The rep's code, shown so people know who gets credit.
    discountCode: hostCodesLive() ? (host?.discount_code ?? null) : null,
  };

  const store = readStoreConfig(process.env, live);
  if (!store) return { visit, state: "closed" };
  return { visit, state: (await checkSoldOut(store)) ? "soldout" : "open" };
});

/** ?host= can arrive as a string or (repeated) an array; the first one counts. */
export function firstParam(v: string | string[] | undefined): string | undefined {
  return Array.isArray(v) ? v[0] : v;
}
