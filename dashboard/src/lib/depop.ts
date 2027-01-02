/**
 * Depop: the cheaper way to buy (their shipping costs the buyer little or nothing).
 * There's no connection to Depop: the site sends people to the listing, and the
 * owner types each sale in on /admin. From there it's a normal mailed order, so
 * the to-do list, rep pages and payouts all work the same.
 */
import { randomUUID } from "node:crypto";
import { DEPOP_PRICE_CENTS, hostCutCents } from "./rules";
import type { Db } from "./supabase/admin";

const LINK_KEY = "depop_link";
const PREFIX = "depop-";

export const isDepop = (shopifyOrderId: string) => shopifyOrderId.startsWith(PREFIX);

/** A https link on depop.com, without tracking junk; null for anything else. */
export function parseDepopLink(raw: unknown): string | null {
  const s = String(raw ?? "").trim();
  if (!s) return null;
  let url: URL;
  try {
    url = new URL(/^https?:\/\//i.test(s) ? s : `https://${s}`);
  } catch {
    return null;
  }
  if (!["depop.com", "www.depop.com"].includes(url.hostname) || url.username || url.port || url.pathname === "/") return null;
  return `https://www.depop.com${url.pathname}`;
}

/** The listing link from /admin. No link: no Depop button anywhere. */
export async function loadDepopLink(db: Db): Promise<string | null> {
  const { data, error } = await db.from("settings").select("value").eq("key", LINK_KEY).maybeSingle();
  if (error) throw error;
  return parseDepopLink(data?.value);
}

/** Saves the link; empty turns the button off. False if it isn't a Depop link. */
export async function saveDepopLink(db: Db, raw: string): Promise<boolean> {
  if (!raw.trim()) {
    const { error } = await db.from("settings").delete().eq("key", LINK_KEY);
    if (error) throw error;
    return true;
  }
  const value = parseDepopLink(raw);
  if (!value) return false;
  const { error } = await db.from("settings").upsert({ key: LINK_KEY, value, updated_at: new Date().toISOString() });
  if (error) throw error;
  return true;
}

export interface DepopSale {
  buyer: string;
  units: number;
  /** What the item sold for, all units together. */
  cents: number;
  hostId: string | null;
}

/** The "log a sale" form on /admin. */
export function parseDepopSale(get: (k: string) => string): { ok: true; sale: DepopSale } | { ok: false; message: string } {
  const buyer = get("buyer").trim().replace(/^@/, "").slice(0, 60);
  const units = Number(get("units") || "1");
  const price = get("price").trim().replace(/^\$/, "");
  if (!buyer) return { ok: false, message: "Add their Depop username." };
  if (!Number.isInteger(units) || units < 1 || units > 50) return { ok: false, message: "How many did they buy?" };
  if (price && !/^\d{1,4}(\.\d{1,2})?$/.test(price)) return { ok: false, message: "The price should look like 9.99." };
  const hostId = get("host").trim() || null;
  return { ok: true, sale: { buyer, units, cents: price ? Math.round(Number(price) * 100) : DEPOP_PRICE_CENTS * units, hostId } };
}

export async function recordDepopSale(db: Db, sale: DepopSale): Promise<void> {
  const { error } = await db.from("orders").insert({
    shopify_order_id: `${PREFIX}${randomUUID()}`,
    host_id: sale.hostId,
    shipping: "alone",
    units: sale.units,
    buyer_name: `@${sale.buyer}`,
    buyer_email: "",
    status: "charged",
    paid_cents: sale.cents,
    host_cut_cents: hostCutCents(sale.units, "alone", sale.hostId !== null),
    attributed_by: sale.hostId ? "code" : null,
  });
  if (error) throw error;
}

export interface DepopSaleRow {
  id: string;
  buyer: string;
  units: number;
  cents: number;
  code: string | null;
  mailed: boolean;
  createdAt: string;
}

/** For /admin: the link, how many people tapped it (and from which rep), and the sales. */
export async function loadDepop(db: Db): Promise<{ link: string | null; taps: number; tapsByHost: Record<string, number>; sales: DepopSaleRow[] }> {
  const [link, taps, orders, hosts] = await Promise.all([
    loadDepopLink(db),
    db.from("depop_taps").select("host_id"),
    db.from("orders").select("id, buyer_name, units, paid_cents, host_id, shipped_at, created_at").like("shopify_order_id", `${PREFIX}%`).neq("status", "cancelled").order("created_at", { ascending: false }),
    db.from("hosts").select("id, discount_code"),
  ]);
  for (const r of [taps, orders, hosts]) if (r.error) throw r.error;
  const tapsByHost: Record<string, number> = {};
  for (const t of taps.data ?? []) if (t.host_id) tapsByHost[t.host_id] = (tapsByHost[t.host_id] ?? 0) + 1;
  return {
    link,
    taps: taps.data?.length ?? 0,
    tapsByHost,
    sales: (orders.data ?? []).map((o) => ({
      id: o.id,
      buyer: o.buyer_name,
      units: o.units,
      cents: o.paid_cents ?? 0,
      code: hosts.data?.find((h) => h.id === o.host_id)?.discount_code ?? null,
      mailed: !!o.shipped_at,
      createdAt: o.created_at,
    })),
  };
}
