/**
 * What the order webhooks do to the database. Every step is safe to repeat:
 * Shopify can deliver the same webhook more than once.
 */
import { randomInt } from "node:crypto";
import { attributeOrder, REP_FALLBACK_CODE } from "./attribution";
import { boxesLive } from "./flags";
import { BOX_MIN_UNITS, classifyOrder, generatePickupCode, hostCutCents, orderPriceCents } from "./rules";
import type { ParsedOrder } from "./shopify";
import type { Json } from "./database.types";
import type { Db } from "./supabase/admin";

const UNIQUE_VIOLATION = "23505";

export type RecordResult =
  | { result: "duplicate" }
  | {
      result: "recorded";
      orderId: string;
      shipping: "box" | "alone";
      boxId: string | null;
      flag: string | null;
      pickupCode: string | null;
    };

/** orders/create: store the order, in its host's open box or as shipping alone. */
export async function recordOrder(db: Db, parsed: ParsedOrder): Promise<RecordResult> {
  const existing = await db.from("orders").select("id").eq("shopify_order_id", parsed.shopifyOrderId).maybeSingle();
  if (existing.error) throw existing.error;
  if (existing.data) return { result: "duplicate" };

  const flags = [...parsed.flags];

  // Who gets credit: the host link (cart attribute) and/or a host discount code.
  // One host at most, counted once (attribution.attributeOrder).
  const hostsById = new Map<string, { boxes_enabled: boolean }>();
  let linkHostId: string | null = null;
  if (parsed.hostCode) {
    const host = await db.from("hosts").select("id, boxes_enabled").eq("code", parsed.hostCode).maybeSingle();
    if (host.error) throw host.error;
    if (host.data) {
      linkHostId = host.data.id;
      hostsById.set(host.data.id, host.data);
    } else flags.push("unknown_host_code");
  }
  let codeHostId: string | null = null;
  let hostDiscountCode: string | null = null;
  if (parsed.discountCodes.length) {
    const coded = await db.from("hosts").select("id, boxes_enabled, discount_code").in("discount_code", parsed.discountCodes);
    if (coded.error) throw coded.error;
    const match = coded.data?.[0];
    if (match) {
      codeHostId = match.id;
      hostDiscountCode = match.discount_code;
      hostsById.set(match.id, match);
    }
    // A discount that isn't a host code: worth a look (price will be off too).
    if (parsed.discountCodes.some((c) => c !== REP_FALLBACK_CODE && !coded.data?.some((h) => h.discount_code === c))) flags.push("other_discount");
  }
  const attribution = attributeOrder(linkHostId, codeHostId);
  if (attribution.flag) flags.push(attribution.flag);
  const hostId = attribution.hostId;
  const hostBoxesEnabled = hostId ? (hostsById.get(hostId)?.boxes_enabled ?? true) : true;

  const classified = classifyOrder(parsed.delivery, hostId !== null, hostBoxesEnabled, boxesLive());
  const shipping = classified.shipping;
  if (classified.flag) flags.push(classified.flag);

  // Before discounts, the lines should cost quantity × unit price; anything else
  // (old variant prices) is worth a look. Discounts are checked above.
  if (parsed.listCents !== orderPriceCents(parsed.units, parsed.delivery)) flags.push("unexpected_price");

  const boxId = shipping === "box" ? await openBoxFor(db, hostId!) : null;
  const flag = flags.length ? flags.join(",") : null;

  // Box orders get a pickup code for the handoff. Codes are unique; on the rare
  // collision, draw a new one.
  let inserted;
  for (let attempt = 0; ; attempt++) {
    const pickupCode = shipping === "box" ? generatePickupCode(randomInt) : null;
    inserted = await db
      .from("orders")
      .insert({
      shopify_order_id: parsed.shopifyOrderId,
      host_id: hostId,
      box_id: boxId,
      shipping,
      units: parsed.units,
      buyer_name: parsed.buyerName,
      buyer_email: parsed.buyerEmail,
      // A box ships to the host; only orders shipping alone need the buyer's address.
      ship_to: shipping === "alone" ? ((parsed.shipTo ?? null) as Json) : null,
      status: "charged",
      paid_cents: parsed.paidCents,
      // Recorded now, owed only once the units count as delivered (rules.unitStatus).
      host_cut_cents: hostCutCents(parsed.units, shipping, hostId !== null),
      pickup_code: pickupCode,
      buyer_key: parsed.buyerKey,
      attributed_by: attribution.by,
      discount_code: hostDiscountCode ?? parsed.discountCodes[0] ?? null,
      flag,
    })
      .select("id, pickup_code")
      .single();
    if (!inserted.error) break;
    const err = inserted.error;
    const codeTaken = err.code === UNIQUE_VIOLATION && /pickup_code/.test(`${err.message} ${err.details ?? ""}`);
    if (codeTaken && attempt < 4) continue;
    if (err.code === UNIQUE_VIOLATION && !codeTaken) return { result: "duplicate" }; // same webhook, in parallel
    throw err;
  }

  if (boxId) await syncFilledAt(db, boxId);
  return { result: "recorded", orderId: inserted.data.id, shipping, boxId, flag, pickupCode: inserted.data.pickup_code };
}

export type CancelResult = { result: "not_found" } | { result: "cancelled"; boxId: string | null };

/** orders/cancelled: mark the order cancelled so it no longer counts in its box. */
export async function cancelOrder(db: Db, shopifyOrderId: string): Promise<CancelResult> {
  const updated = await db
    .from("orders")
    .update({ status: "cancelled" })
    .eq("shopify_order_id", shopifyOrderId)
    .select("box_id, shipping")
    .maybeSingle();
  if (updated.error) throw updated.error;
  if (!updated.data) return { result: "not_found" };

  const boxId = updated.data.shipping === "box" ? updated.data.box_id : null;
  if (boxId) await syncFilledAt(db, boxId);
  return { result: "cancelled", boxId };
}

/** The host's open box, opening a new one if there isn't one. */
async function openBoxFor(db: Db, hostId: string): Promise<string> {
  for (let attempt = 0; attempt < 2; attempt++) {
    const open = await db.from("boxes").select("id").eq("host_id", hostId).eq("status", "open").maybeSingle();
    if (open.error) throw open.error;
    if (open.data) {
      // Everyone in it was cancelled (say, a box that never filled): it starts over with this order.
      const live = await db.from("orders").select("id").eq("box_id", open.data.id).neq("status", "cancelled");
      if (live.error) throw live.error;
      if (!live.data?.length) await must(db.from("boxes").update({ opened_at: new Date().toISOString(), filled_at: null }).eq("id", open.data.id));
      return open.data.id;
    }

    const created = await db.from("boxes").insert({ host_id: hostId }).select("id").single();
    if (!created.error) return created.data.id;
    // Another webhook opened it a moment ago (one open box per host): read it again.
    if (created.error.code !== UNIQUE_VIOLATION) throw created.error;
  }
  throw new Error(`Could not open a box for host ${hostId}`);
}

/**
 * Keeps boxes.filled_at in step with the box's mount count while it's open:
 * set when it reaches 3, cleared if a cancellation drops it below that.
 */
async function syncFilledAt(db: Db, boxId: string): Promise<void> {
  const box = await db.from("boxes").select("status, filled_at").eq("id", boxId).single();
  if (box.error) throw box.error;
  if (box.data.status !== "open") return;

  const live = await db.from("orders").select("units").eq("box_id", boxId).eq("shipping", "box").neq("status", "cancelled");
  if (live.error) throw live.error;

  const full = (live.data ?? []).reduce((n, o) => n + o.units, 0) >= BOX_MIN_UNITS;
  if (full && !box.data.filled_at) {
    await must(db.from("boxes").update({ filled_at: new Date().toISOString() }).eq("id", boxId).is("filled_at", null));
  } else if (!full && box.data.filled_at) {
    await must(db.from("boxes").update({ filled_at: null }).eq("id", boxId));
  }
}

async function must(query: PromiseLike<{ error: unknown }>) {
  const { error } = await query;
  if (error) throw error;
}
