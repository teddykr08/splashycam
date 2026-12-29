/**
 * Server-only data access for the private host dashboard (/h/[token]).
 * Everything is looked up by the host's secret dashboard_token, and every query
 * is scoped to that host's id, so a host only ever sees their own rows.
 */
import { buildHostDashboard, type HostDashboard } from "./host-dashboard";
import { schoolKey } from "./launch";
import { buildRepRows, parseRepCode, type RepHost } from "./reps";
import type { HostForLink } from "./store";
import { createAdminClient, type Db } from "./supabase/admin";
import { parseHostCode } from "./variants";

/** dashboard_token is 36 lowercase hex characters (migration 0009). */
const TOKEN = /^[0-9a-f]{36}$/;

export interface DashboardHost {
  id: string;
  name: string | null;
  instagram: string | null;
  code: string;
  school: string | null;
  boxes_enabled: boolean;
  ship_to: unknown;
  discount_code: string | null;
  slug: string | null;
}

export async function findHostByToken(token: string): Promise<DashboardHost | null> {
  if (!TOKEN.test(token)) return null;
  const { data, error } = await createAdminClient()
    .from("hosts")
    .select("id, name, instagram, code, school, ship_to, boxes_enabled, discount_code, slug")
    .eq("dashboard_token", token)
    .maybeSingle();
  if (error) throw error;
  return data;
}

type LinkHost = HostForLink & { id: string; discount_code: string | null; shopify_discount_id: string | null };
const LINK_HOST = "id, code, school, boxes_enabled, ship_to, discount_code, shopify_discount_id";

/** The host behind a ?host= code on "/", or null for a missing/unknown code. */
export async function findHostByCode(raw: unknown): Promise<LinkHost | null> {
  const code = parseHostCode(raw);
  if (!code) return null;
  const { data, error } = await createAdminClient().from("hosts").select(LINK_HOST).eq("code", code).maybeSingle();
  if (error) throw error;
  return data;
}

/** The host behind the code people type on the buy page ("67"), or null. */
export async function findHostByRepCode(raw: unknown): Promise<LinkHost | null> {
  const code = parseRepCode(raw);
  if (!code) return null;
  const { data, error } = await createAdminClient().from("hosts").select(LINK_HOST).eq("discount_code", code).maybeSingle();
  if (error) throw error;
  return data;
}

/**
 * Reservations for this host: every one made through their link (host_id), plus
 * ones made without any host link whose school matches theirs (schoolKey).
 */
export async function countSchoolReservations(db: Db, host: Pick<DashboardHost, "id" | "school">): Promise<number> {
  const [linked, unlinked] = await Promise.all([
    db.from("reservations").select("id", { count: "exact", head: true }).eq("host_id", host.id),
    host.school ? db.from("reservations").select("school").is("host_id", null) : Promise.resolve({ data: [], error: null }),
  ]);
  if (linked.error) throw linked.error;
  if (unlinked.error) throw unlinked.error;
  const key = host.school ? schoolKey(host.school) : null;
  const matched = key ? (unlinked.data ?? []).filter((r) => schoolKey(r.school) === key).length : 0;
  return (linked.count ?? 0) + matched;
}

export async function loadHostDashboard(
  token: string,
): Promise<{ host: DashboardHost; dashboard: HostDashboard; reservations: number; money: { owedCents: number; pendingCents: number; paidCents: number } } | null> {
  const host = await findHostByToken(token);
  if (!host) return null;

  const db = createAdminClient();
  const [orders, boxes, payouts, reservations] = await Promise.all([
    db
      .from("orders")
      .select("id, host_id, buyer_name, units, shipping, status, box_id, pickup_code, handed_off_at, handoff_locked_at, buyer_response, flag, host_cut_cents, shipped_at, attributed_by, created_at")
      .eq("host_id", host.id),
    db.from("boxes").select("id, status, opened_at, filled_at, delivered_at").eq("host_id", host.id),
    db.from("payouts").select("host_id, amount_cents, paid_at").eq("host_id", host.id),
    countSchoolReservations(db, host),
  ]);
  for (const r of [orders, boxes, payouts]) if (r.error) throw r.error;

  return {
    host,
    dashboard: buildHostDashboard(orders.data ?? [], boxes.data ?? [], payouts.data ?? [], new Date()),
    reservations,
    // Same numbers as /admin: what each unit earns (cancelled orders excluded), and payouts.
    money: (({ owedCents, pendingCents, paidCents }) => ({ owedCents, pendingCents, paidCents }))(
      buildRepRows([{ id: host.id } as RepHost], orders.data ?? [], payouts.data ?? [])[0],
    ),
  };
}
