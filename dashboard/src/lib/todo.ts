/**
 * The to-do list at the top of /admin. Nobody writes it: every item comes from
 * the real orders, boxes and reps, and goes away when the thing is done.
 * buildTodos is pure, tested in todo.test.ts.
 */
import { isDepop } from "./depop";
import { loadRepRows, type RepRow } from "./reps";
import { boxReady, boxState, shopDate, soloShipDate } from "./rules";
import { addressLines } from "./school-box";
import { EMAILED, hasFlag, settle, SORTED, STOCK_DONE } from "./settle";
import type { Db } from "./supabase/admin";

const DAY_MS = 24 * 60 * 60 * 1000;
/** A shipped box the host hasn't said arrived. */
export const CHASE_BOX_DAYS = 7;
/** A box that arrived with people still not marked. */
export const CHASE_MARKS_DAYS = 3;

export type TodoKind = "refund" | "stray" | "no" | "mail" | "ship" | "email" | "stock" | "chase" | "mark" | "pay" | "code";

export interface TodoPerson {
  orderId: string;
  shopifyId: string;
  depop: boolean;
  name: string;
  email: string;
  units: number;
  /** Something about just this person: "ship by Jan 4", "MALIBU says...". */
  note: string | null;
}

export interface Todo {
  kind: TodoKind;
  /** The box or rep it's about; null when it's a list of orders. */
  id: string | null;
  /** Late, or somebody's waiting on their money. */
  urgent: boolean;
  /** Rep code. */
  who: string | null;
  instagram: string | null;
  units: number;
  cents: number;
  address: string[];
  people: TodoPerson[];
}

export interface TodoOrder {
  id: string;
  shopify_order_id: string;
  host_id: string | null;
  box_id: string | null;
  buyer_name: string;
  buyer_email: string;
  units: number;
  shipping: "box" | "alone";
  status: string;
  handed_off_at: string | null;
  buyer_response: string;
  flag: string | null;
  shipped_at: string | null;
  created_at: string;
}
export interface TodoBox {
  id: string;
  host_id: string;
  status: string;
  opened_at: string;
  filled_at: string | null;
  shipped_at: string | null;
  delivered_at: string | null;
}
export type TodoRep = Pick<RepRow, "id" | "discount_code" | "instagram" | "shopify_discount_id" | "dueCents"> & { boxes_enabled: boolean; ship_to?: unknown };

/** They paid the school box price but the box was off, so we have no address. */
const STRAY_FLAGS = ["box_host_no_boxes", "box_without_host", "boxes_not_live"];

export function buildTodos(orders: TodoOrder[], boxes: TodoBox[], reps: TodoRep[], codesLive: boolean, now = new Date()): Todo[] {
  const live = orders.filter((o) => o.status !== "cancelled").sort((a, b) => a.created_at.localeCompare(b.created_at));
  const rep = (id: string | null) => reps.find((r) => r.id === id) ?? null;
  const person = (o: TodoOrder, note: string | null = null): TodoPerson => ({
    orderId: o.id,
    shopifyId: o.shopify_order_id,
    depop: isDepop(o.shopify_order_id),
    name: o.buyer_name,
    email: o.buyer_email,
    units: o.units,
    note,
  });
  const item = (kind: TodoKind, list: TodoPerson[], more: Partial<Todo> = {}): Todo => ({
    kind,
    id: null,
    urgent: false,
    who: null,
    instagram: null,
    cents: 0,
    address: [],
    people: list,
    units: list.reduce((n, p) => n + p.units, 0),
    ...more,
  });
  const olderThan = (iso: string | null, days: number) => !!iso && now.getTime() - new Date(iso).getTime() > days * DAY_MS;
  const todos: Todo[] = [];

  const isStray = (o: TodoOrder) => STRAY_FLAGS.some((f) => hasFlag(o.flag, f));
  const strays = live.filter((o) => isStray(o) && !o.shipped_at);
  if (strays.length) todos.push(item("stray", strays.map((o) => person(o)), { urgent: true }));

  const said = live.filter((o) => !hasFlag(o.flag, SORTED) && ["buyer_no", "rep_no"].includes(settle(o, now).state));
  if (said.length) {
    const note = (o: TodoOrder) => `${settle(o, now).state === "buyer_no" ? "they say no" : "the host says no"} · ${o.shipping === "box" ? "school box" : "mailed"} · ${rep(o.host_id)?.discount_code ?? "no rep"}`;
    todos.push(item("no", said.map((o) => person(o, note(o))), { urgent: true }));
  }

  const toMail = live.filter((o) => o.shipping === "alone" && !o.shipped_at && !isStray(o));
  if (toMail.length) {
    const due = (o: TodoOrder) => soloShipDate(new Date(o.created_at));
    todos.push(item("mail", toMail.map((o) => person(o, `${isDepop(o.shopify_order_id) ? "Depop · " : ""}mail by ${due(o)}`)), { urgent: toMail.some((o) => shopDate(now) >= due(o)) }));
  }

  for (const b of boxes) {
    const mine = live.filter((o) => o.box_id === b.id);
    if (!mine.length) continue;
    const r = rep(b.host_id);
    const about = { id: b.id, who: r?.discount_code ?? null, instagram: r?.instagram ?? null };
    const people = mine.map((o) => person(o));

    if (b.status === "open") {
      const { stage, at } = boxState({ openedAt: new Date(b.opened_at), filledAt: b.filled_at ? new Date(b.filled_at) : null }, now);
      if (stage === "refund" || (!b.filled_at && r && !boxReady({ boxes_enabled: r.boxes_enabled, ship_to: r.ship_to ?? null }))) todos.push(item("refund", people, { ...about, urgent: true }));
      else if (stage === "closed") todos.push(item("ship", people, { ...about, address: addressLines(r?.ship_to), urgent: olderThan(at.toISOString(), 2) }));
      continue;
    }
    if (b.status !== "shipped") continue;
    const noEmail = mine.filter((o) => !hasFlag(o.flag, EMAILED));
    if (noEmail.length && !b.delivered_at) todos.push(item("email", noEmail.map((o) => person(o)), { ...about, urgent: true }));
    if (mine.some((o) => !hasFlag(o.flag, STOCK_DONE))) todos.push(item("stock", [], { ...about, units: people.reduce((n, p) => n + p.units, 0) }));
    if (!b.delivered_at && olderThan(b.shipped_at, CHASE_BOX_DAYS)) todos.push(item("chase", [], about));
    const unmarked = mine.filter((o) => settle(o, now).state === "waiting");
    if (unmarked.length && olderThan(b.delivered_at, CHASE_MARKS_DAYS)) todos.push(item("mark", unmarked.map((o) => person(o)), about));
  }

  for (const r of reps) {
    const about = { id: r.id, who: r.discount_code, instagram: r.instagram };
    if (r.dueCents > 0) todos.push(item("pay", [], { ...about, cents: r.dueCents }));
    if (codesLive && r.discount_code && !r.shopify_discount_id) todos.push(item("code", [], about));
  }

  return todos.sort((a, b) => Number(b.urgent) - Number(a.urgent)); // stable: keeps the order above
}

export async function loadTodos(db: Db, codesLive: boolean, rows?: RepRow[], now = new Date()): Promise<Todo[]> {
  const [orders, boxes, hosts, reps] = await Promise.all([
    db
      .from("orders")
      .select("id, shopify_order_id, host_id, box_id, buyer_name, buyer_email, units, shipping, status, handed_off_at, buyer_response, flag, shipped_at, created_at")
      .neq("status", "cancelled"),
    db.from("boxes").select("id, host_id, status, opened_at, filled_at, shipped_at, delivered_at").in("status", ["open", "shipped"]),
    db.from("hosts").select("id, ship_to, boxes_enabled"),
    rows ?? loadRepRows(db),
  ]);
  for (const r of [orders, boxes, hosts]) if (r.error) throw r.error;
  const withAddress = reps.map((r) => {
    const h = hosts.data?.find((x) => x.id === r.id);
    return { ...r, boxes_enabled: h?.boxes_enabled ?? false, ship_to: h?.ship_to ?? null };
  });
  return buildTodos(orders.data ?? [], boxes.data ?? [], withAddress, codesLive, now);
}
