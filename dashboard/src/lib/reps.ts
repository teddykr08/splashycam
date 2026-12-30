/**
 * Simple rep tracking. A rep (a row in `hosts`) has a vanity link
 * splashycam.shop/<slug> and a Shopify discount code. An order counts for a rep
 * through their link (the "host" cart attribute) or their code, never twice
 * (attribution.ts). Each unit earns them HOST_CUT_CENTS ($2.50, or $5 in a school box); "mark
 * paid" records a payout of whatever is still owed.
 */
import { randomInt } from "node:crypto";
import { makeHostCode } from "./admin-view";
import { DISCOUNT_CODE, GAME_CODE, REP_FALLBACK_CODE } from "./attribution";
import { HOST_CUT_CENTS, payoutWeekStart, type Shipping } from "./rules";
import { settle } from "./settle";
import type { Db } from "./supabase/admin";

export const SITE = "https://www.splashycam.shop";

/** Paths the site already uses (or may), so a rep can't take them as a slug. */
export const RESERVED_SLUGS = new Set([
  "360", "admin", "api", "buy", "cart", "checkout", "game", "h", "help", "host", "hosts", "how", "icon", "login",
  "o", "order", "orders", "play", "privacy", "rep", "reps", "shop", "story", "terms", "www",
]);

/** "  Ontario " → "ontario"; null if it can't be a slug (or is reserved). */
export function parseSlug(raw: unknown): string | null {
  const s = String(raw ?? "").trim().toLowerCase().replace(/^\/+/, "");
  return /^[a-z0-9-]{2,40}$/.test(s) && !RESERVED_SLUGS.has(s) ? s : null;
}

/** " ontario2 " → "ONTARIO2"; null if Shopify wouldn't take it as a code here. */
export function parseRepCode(raw: unknown): string | null {
  const s = String(raw ?? "").trim().toUpperCase();
  return s !== GAME_CODE && s !== REP_FALLBACK_CODE && DISCOUNT_CODE.test(s) ? s : null;
}

export const repLink = (slug: string) => `${SITE}/${slug}`;

/**
 * The slug a code gets automatically: lowercase, "_" → "-" (ONTARIO → ontario).
 * Null when that would be a page on the site (a code like BUY or ADMIN).
 */
export function slugForCode(code: string): string | null {
  return parseSlug(code.toLowerCase().replace(/_/g, "-"));
}

/** After a code change: the new slug, or null to keep the current one (edited by hand, or no valid slug). */
export function slugAfterCodeChange(rep: { slug_custom: boolean }, newCode: string): string | null {
  return rep.slug_custom ? null : slugForCode(newCode);
}

/** A slug typed by hand counts as custom unless it's exactly what the code gives. */
export function isCustomSlug(code: string | null, slug: string): boolean {
  return !code || slugForCode(code) !== slug;
}

/**
 * Link-preview fetchers (Instagram/iMessage/Snapchat/Discord cards…) and
 * crawlers open the link without a person behind it, so they don't count.
 */
export function isPreviewBot(userAgent: string | null): boolean {
  if (!userAgent) return true;
  return /bot|crawl|spider|preview|facebookexternalhit|meta-externalagent|whatsapp|snapchat|discord|slack|telegram|embedly|curl|wget|python-requests|headless/i.test(
    userAgent,
  );
}

// ---------------------------------------------------------------- new rep

export const CODE_HELP = "Codes are 2-30 letters or numbers (- and _ are ok too).";
const UNIQUE_VIOLATION = "23505";

export type NewRep = { ok: true; id: string; code: string; slug: string; token: string } | { ok: false; message: string };

/**
 * A new rep from a code (+ optional Instagram), from /admin or the public /hosts
 * signup. Same rules both ways: capitals, unique, and the slug (the code in
 * lowercase) can't be a page on the site.
 */
export async function createRep(db: Db, rawCode: unknown, instagram: string | null): Promise<NewRep> {
  const code = parseRepCode(rawCode);
  if (!code) return { ok: false, message: CODE_HELP };
  const slug = slugForCode(code);
  if (!slug) return { ok: false, message: `${code} is taken. Pick another code.` };

  for (let attempt = 0; attempt < 5; attempt++) {
    // hosts.code: the internal id carried in the "host" cart attribute.
    const { data, error } = await db
      .from("hosts")
      .insert({ discount_code: code, slug, instagram, code: makeHostCode(code, randomInt), boxes_enabled: false })
      .select("id, dashboard_token")
      .single();
    if (!error) return { ok: true, id: data.id, code, slug, token: data.dashboard_token };
    if (error.code !== UNIQUE_VIOLATION) {
      console.error("[createRep]", error);
      return { ok: false, message: "Couldn't save. Try again." };
    }
    const which = uniqueClash(error);
    if (which === "slug" || which === "code") return { ok: false, message: `${code} is taken. Pick another code.` };
    // internal host code collision: draw another
  }
  return { ok: false, message: "Couldn't save. Try again." };
}

/** Which unique column a 23505 was about. */
export function uniqueClash(e: { message: string; details?: string | null }): "slug" | "code" | "hostcode" | "other" {
  const s = `${e.message} ${e.details ?? ""}`;
  return /slug/.test(s) ? "slug" : /discount_code/.test(s) ? "code" : /code/.test(s) ? "hostcode" : "other";
}

/**
 * Delete a rep. Only one with no orders, boxes or payouts: those are money
 * records, so a rep who has sold something stays (edit them instead).
 * Reservations made through them keep, without the rep.
 */
export async function deleteRep(db: Db, hostId: string): Promise<{ ok: true } | { ok: false; message: string }> {
  const [orders, boxes, payouts] = await Promise.all(
    (["orders", "boxes", "payouts"] as const).map((t) => db.from(t).select("id").eq("host_id", hostId)),
  );
  for (const r of [orders, boxes, payouts]) if (r.error) throw r.error;
  if (orders.data?.length || boxes.data?.length || payouts.data?.length) {
    return { ok: false, message: "This rep has orders or payouts, so they can't be deleted." };
  }
  const { error } = await db.from("hosts").delete().eq("id", hostId);
  if (error) throw error;
  return { ok: true };
}

// ---------------------------------------------------------------- the visit

/**
 * /<slug>: count the visit (people only) and send them to the buy page with the
 * rep attached. Unknown slug → the home page.
 */
export async function visitRedirect(db: Db, rawSlug: string, userAgent: string | null): Promise<string> {
  const slug = parseSlug(rawSlug);
  if (!slug) return "/";
  let code: string | null;
  if (isPreviewBot(userAgent)) {
    const found = await db.from("hosts").select("code").eq("slug", slug).maybeSingle();
    if (found.error) throw found.error;
    code = found.data?.code ?? null;
  } else {
    const counted = await db.rpc("count_link_visit", { p_slug: slug });
    if (counted.error) throw counted.error;
    code = counted.data ?? null;
  }
  return code ? `/buy?host=${encodeURIComponent(code)}` : "/";
}

// ---------------------------------------------------------------- the table

export interface RepHost {
  id: string;
  discount_code: string | null;
  slug: string | null;
  /** True once the slug was edited by hand: it no longer follows the code. */
  slug_custom: boolean;
  instagram: string | null;
  shopify_discount_id: string | null;
  link_visits: number;
  school: string | null;
  boxes_enabled: boolean;
  ship_to: unknown;
}
export interface RepOrder {
  host_id: string | null;
  units: number;
  shipping: Shipping;
  status: string;
  attributed_by: string | null;
  handed_off_at: string | null;
  buyer_response: string;
  flag: string | null;
  shipped_at: string | null;
}
export interface RepPayout {
  host_id: string;
  amount_cents: number;
}

export interface RepRow extends RepHost {
  /** Orders through their link, including ones that also used their code. */
  viaLink: number;
  /** Orders with only their code (no link). */
  viaCodeOnly: number;
  units: number;
  /** Earned so far: only units somebody said the buyer got (settle.ts). */
  owedCents: number;
  /** Units nobody has confirmed yet. */
  pendingCents: number;
  paidCents: number;
  /** owed − paid: what "mark paid" pays. */
  dueCents: number;
}

/** One row per rep. Cancelled orders don't count. Orders made before attribution existed count as link. */
export function buildRepRows(hosts: RepHost[], orders: RepOrder[], payouts: RepPayout[], now = new Date()): RepRow[] {
  return hosts.map((h) => {
    const mine = orders.filter((o) => o.host_id === h.id && o.status !== "cancelled");
    const units = mine.reduce((n, o) => n + o.units, 0);
    const cut = (list: RepOrder[]) => list.reduce((n, o) => n + o.units * HOST_CUT_CENTS[o.shipping], 0);
    const owedCents = cut(mine.filter((o) => settle(o, now).owed));
    const pendingCents = cut(mine.filter((o) => !settle(o, now).owed));
    const paidCents = payouts.filter((p) => p.host_id === h.id).reduce((n, p) => n + p.amount_cents, 0);
    return {
      ...h,
      viaLink: mine.filter((o) => o.attributed_by !== "code").length,
      viaCodeOnly: mine.filter((o) => o.attributed_by === "code").length,
      units,
      owedCents,
      pendingCents,
      paidCents,
      dueCents: Math.max(0, owedCents - paidCents),
    };
  });
}

export async function loadRepRows(db: Db): Promise<RepRow[]> {
  const [hosts, orders, payouts] = await Promise.all([
    db
      .from("hosts")
      .select("id, discount_code, slug, slug_custom, instagram, shopify_discount_id, link_visits, school, boxes_enabled, ship_to")
      .order("created_at", { ascending: false }),
    db.from("orders").select("host_id, units, shipping, status, attributed_by, handed_off_at, buyer_response, flag, shipped_at").not("host_id", "is", null),
    db.from("payouts").select("host_id, amount_cents"),
  ]);
  for (const r of [hosts, orders, payouts]) if (r.error) throw r.error;
  return buildRepRows(hosts.data ?? [], orders.data ?? [], payouts.data ?? []);
}

// ---------------------------------------------------------------- mark paid

/**
 * Records a payout of everything the rep is still owed (nothing if it's 0).
 * Payouts are one row per rep per week (Monday, Pacific), so a second payment
 * in the same week adds to that row.
 */
export async function recordPayout(db: Db, hostId: string, now: Date): Promise<{ paidCents: number }> {
  const [orders, payouts] = await Promise.all([
    db.from("orders").select("host_id, units, shipping, status, attributed_by, handed_off_at, buyer_response, flag, shipped_at").eq("host_id", hostId),
    db.from("payouts").select("id, host_id, amount_cents, week_start").eq("host_id", hostId),
  ]);
  if (orders.error) throw orders.error;
  if (payouts.error) throw payouts.error;
  const [row] = buildRepRows([{ id: hostId } as RepHost], orders.data ?? [], payouts.data ?? []);
  if (row.dueCents <= 0) return { paidCents: 0 };

  const week = payoutWeekStart(now);
  const paidAt = now.toISOString();
  const thisWeek = (payouts.data ?? []).find((p) => p.week_start === week);
  const saved = thisWeek
    ? await db
        .from("payouts")
        .update({ amount_cents: thisWeek.amount_cents + row.dueCents, paid_at: paidAt })
        .eq("id", thisWeek.id)
    : await db.from("payouts").insert({ host_id: hostId, week_start: week, amount_cents: row.dueCents, paid_at: paidAt });
  if (saved.error) throw saved.error;
  return { paidCents: row.dueCents };
}
