/** Server-only data access for the buyer order page (/o/[key]). */
import { buildBuyerView, type BuyerView } from "./buyer-view";
import { createAdminClient } from "./supabase/admin";

/** Every order made with this key: normally one, more if they paid twice from the same checkout link. */
export async function loadBuyerViews(key: string, now = new Date()): Promise<BuyerView[]> {
  const db = createAdminClient();
  const orders = await db
    .from("orders")
    .select("id, buyer_name, units, shipping, status, pickup_code, handed_off_at, buyer_response, shipped_at, created_at, box_id")
    .eq("buyer_key", key)
    .order("created_at", { ascending: false });
  if (orders.error) throw orders.error;
  const boxIds = (orders.data ?? []).map((o) => o.box_id).filter((id): id is string => !!id);
  const boxes = boxIds.length ? await db.from("boxes").select("id, status, opened_at, filled_at, shipped_at, delivered_at").in("id", boxIds) : null;
  if (boxes?.error) throw boxes.error;
  return (orders.data ?? []).map((o) => buildBuyerView(o, boxes?.data?.find((b) => b.id === o.box_id) ?? null, now));
}
