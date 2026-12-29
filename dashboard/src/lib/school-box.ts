/**
 * Server-only: school boxes. The owner turns one on per rep in /admin, the rep
 * accepts on their page with an address, and it runs on how full it is
 * (rules.boxState). Used by the buy page, the rep's page and /admin.
 */
import { boxReady, boxState, boxTakesOrders, HOST_CUT_CENTS, shopDate, type BoxState } from "./rules";
import { settle, type Settled } from "./settle";
import type { Db } from "./supabase/admin";

export interface BoxProgress {
  units: number;
  /** "empty" until the first order. */
  stage: BoxState["stage"] | "empty";
  /** filling: refund date; closing: when it closes. ISO. */
  at: string | null;
}

const LIVE = "id, box_id, buyer_name, buyer_email, units, status, handed_off_at, shipping, buyer_response, flag";

/** What buyers see for this rep: null unless their box is on, accepted and taking orders. */
export async function loadBoxProgress(
  db: Db,
  host: { id: string; boxes_enabled: boolean; ship_to: unknown },
  now = new Date(),
): Promise<BoxProgress | null> {
  if (!boxReady(host)) return null;
  const box = await db.from("boxes").select("id, opened_at, filled_at").eq("host_id", host.id).eq("status", "open").maybeSingle();
  if (box.error) throw box.error;
  if (!box.data) return { units: 0, stage: "empty", at: null };
  const facts = { openedAt: new Date(box.data.opened_at), filledAt: box.data.filled_at ? new Date(box.data.filled_at) : null };
  const orders = await db.from("orders").select("units").eq("box_id", box.data.id).neq("status", "cancelled");
  if (orders.error) throw orders.error;
  const units = (orders.data ?? []).reduce((n, o) => n + o.units, 0);
  if (units === 0) return { units: 0, stage: "empty", at: null };
  if (!boxTakesOrders(facts, now)) return null;
  const { stage, at } = boxState(facts, now);
  return { units, stage, at: at.toISOString() };
}

export interface ShipTo {
  name: string;
  address1: string;
  address2: string;
  city: string;
  state: string;
  zip: string;
}

/** The rep's "yes, i'm in" form: a real US mailing address. */
export function parseShipTo(get: (k: string) => string): { ok: true; shipTo: ShipTo } | { ok: false; message: string } {
  const v = (k: string) => get(k).trim().replace(/\s+/g, " ").slice(0, 120);
  const shipTo: ShipTo = {
    name: v("name"),
    address1: v("address1"),
    address2: v("address2"),
    city: v("city"),
    state: v("state").toUpperCase(),
    zip: v("zip"),
  };
  if (!shipTo.name || !shipTo.address1 || !shipTo.city) return { ok: false, message: "Fill in your name, street and city." };
  if (!/^[A-Z]{2}$/.test(shipTo.state)) return { ok: false, message: "State is two letters, like CA." };
  if (!/^\d{5}(-\d{4})?$/.test(shipTo.zip)) return { ok: false, message: "That ZIP code doesn't look right." };
  return { ok: true, shipTo };
}

export function addressLines(raw: unknown): string[] {
  const a = raw as Partial<ShipTo> | null;
  if (!a?.address1) return [];
  return [a.name, a.address1, a.address2, `${a.city}, ${a.state} ${a.zip}`].filter((x): x is string => !!x);
}

export interface BoxView {
  id: string;
  code: string | null;
  school: string | null;
  /** "hostout": we turned it off before it filled, so it never will. Refund it. */
  stage: BoxState["stage"] | "shipped" | "hostout";
  at: string | null;
  address: string[];
  orders: { id: string; name: string; email: string; units: number; state: Settled }[];
  units: number;
  cutCents: number;
  /** The rep said it arrived. */
  arrived: boolean;
}

/** /admin: open boxes, and shipped ones until everyone in them is marked. */
export async function loadBoxes(db: Db, now = new Date()): Promise<BoxView[]> {
  const boxes = await db
    .from("boxes")
    .select("id, host_id, status, opened_at, filled_at, delivered_at")
    .in("status", ["open", "shipped"])
    .order("opened_at", { ascending: true });
  if (boxes.error) throw boxes.error;
  if (!boxes.data?.length) return [];
  const [hosts, orders] = await Promise.all([
    db.from("hosts").select("id, discount_code, school, ship_to, boxes_enabled").in("id", boxes.data.map((b) => b.host_id)),
    db.from("orders").select(LIVE).in("box_id", boxes.data.map((b) => b.id)).neq("status", "cancelled"),
  ]);
  if (hosts.error) throw hosts.error;
  if (orders.error) throw orders.error;
  return boxes.data
    .map((b): BoxView => {
      const host = hosts.data?.find((h) => h.id === b.host_id);
      const mine = (orders.data ?? []).filter((o) => o.box_id === b.id);
      const units = mine.reduce((n, o) => n + o.units, 0);
      const state = boxState({ openedAt: new Date(b.opened_at), filledAt: b.filled_at ? new Date(b.filled_at) : null }, now);
      return {
        id: b.id,
        code: host?.discount_code ?? null,
        school: host?.school ?? null,
        stage: b.status !== "open" ? "shipped" : !b.filled_at && host && !boxReady(host) ? "hostout" : state.stage,
        at: b.status === "open" ? state.at.toISOString() : null,
        address: addressLines(host?.ship_to),
        orders: mine.map((o) => ({ id: o.id, name: o.buyer_name, email: o.buyer_email, units: o.units, state: settle(o).state })),
        units,
        cutCents: units * HOST_CUT_CENTS.box,
        arrived: !!b.delivered_at,
      };
    })
    .filter((b) => b.orders.length > 0 && (b.stage !== "shipped" || b.orders.some((o) => o.state === "waiting")));
}

const STRAY_FLAGS = ["box_host_no_boxes", "box_without_host", "boxes_not_live"];

export interface StrayOrder {
  id: string;
  name: string;
  email: string;
  units: number;
}

/**
 * Paid the school box price but isn't in a box: they were already at checkout
 * when it got turned off. We have no address for them, so the owner has to act.
 */
export async function loadStrayBoxOrders(db: Db): Promise<StrayOrder[]> {
  const { data, error } = await db.from("orders").select("id, buyer_name, buyer_email, units, flag, shipped_at").not("flag", "is", null).neq("status", "cancelled");
  if (error) throw error;
  return (data ?? [])
    .filter((o) => !o.shipped_at && o.flag?.split(",").some((f) => STRAY_FLAGS.includes(f)))
    .map((o) => ({ id: o.id, name: o.buyer_name, email: o.buyer_email, units: o.units }));
}

/**
 * The box is off: us in /admin, or the rep saying no. Forgets the rep's yes, so
 * turning it back on asks them again. A full box keeps its address: it still ships.
 */
export async function closeBoxOffer(db: Db, hostId: string): Promise<void> {
  const open = await db.from("boxes").select("filled_at").eq("host_id", hostId).eq("status", "open").maybeSingle();
  if (open.error) throw open.error;
  const { error } = await db
    .from("hosts")
    .update(open.data?.filled_at ? { boxes_enabled: false } : { boxes_enabled: false, ship_to: null })
    .eq("id", hostId);
  if (error) throw error;
}

export interface OrderCheck {
  id: string;
  name: string;
  email: string;
  units: number;
  rep: string | null;
  shipping: "box" | "alone";
  state: Settled;
  /** YYYY-MM-DD, shop time. */
  ordered: string;
}

/** Every order where a rep's pay or a refund is up to us: shipped ones nobody confirmed, and anything somebody says went wrong. */
export async function loadOrderChecks(db: Db): Promise<OrderCheck[]> {
  const [orders, hosts] = await Promise.all([
    db.from("orders").select(`${LIVE}, host_id, created_at`).neq("status", "cancelled").order("created_at", { ascending: true }),
    db.from("hosts").select("id, discount_code"),
  ]);
  if (orders.error) throw orders.error;
  if (hosts.error) throw hosts.error;
  return (orders.data ?? [])
    .map((o) => ({
      id: o.id,
      name: o.buyer_name,
      email: o.buyer_email,
      units: o.units,
      rep: hosts.data?.find((h) => h.id === o.host_id)?.discount_code ?? null,
      shipping: o.shipping,
      state: settle(o).state,
      ordered: shopDate(new Date(o.created_at)),
    }))
    .filter((o) => ["buyer_no", "disputed", "rep_no", "rep_only"].includes(o.state) || (o.state === "waiting" && o.shipping === "alone" && !!o.rep));
}
