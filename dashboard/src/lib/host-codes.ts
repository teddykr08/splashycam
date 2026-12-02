/**
 * Server-only: make sure a rep's discount code (typed in /admin) exists in
 * Shopify as "$2 off Ship to me", and remember its Shopify id. Only while
 * HOST_CODES is on. A code that's already in Shopify (made by hand) is adopted.
 * Until it has an id, /admin shows the code as "not in Shopify" and saving the
 * row again retries.
 */
import { createHostDiscount, findDiscountIdByCode, readAdminConfig } from "./shopify-admin";
import type { Db } from "./supabase/admin";

export type SyncCodeResult = { ok: true } | { ok: false; message: string };

export async function syncShopifyDiscount(
  db: Db,
  hostId: string,
  env: Record<string, string | undefined> = process.env,
  fetchImpl: typeof fetch = fetch,
): Promise<SyncCodeResult> {
  const host = await db.from("hosts").select("id, name, code, discount_code, shopify_discount_id").eq("id", hostId).single();
  if (host.error) throw host.error;
  const code = host.data.discount_code;
  if (!code || host.data.shopify_discount_id) return { ok: true };

  const admin = readAdminConfig(env);
  if (!admin.ok) return { ok: false, message: admin.reason };
  const variantId = env.SHOPIFY_VARIANT_SHIP_TO_ME?.trim() ?? "";
  if (!/^\d+$/.test(variantId)) return { ok: false, message: "SHOPIFY_VARIANT_SHIP_TO_ME isn't set" };

  let id: string | null;
  try {
    const created = await createHostDiscount(
      admin.config,
      { code, hostName: host.data.name, hostCode: host.data.code, variantId, startsAt: new Date() },
      fetchImpl,
    );
    if (created.ok) id = created.id;
    else if (created.taken) id = await findDiscountIdByCode(admin.config, code, fetchImpl);
    else return { ok: false, message: created.message };
  } catch (error) {
    console.error("[host code]", error);
    return { ok: false, message: error instanceof Error ? error.message : "Shopify request failed" };
  }
  if (!id) return { ok: false, message: `${code} is taken in Shopify but couldn't be found` };

  // Only if the code hasn't been changed meanwhile.
  const saved = await db.from("hosts").update({ shopify_discount_id: id }).eq("id", hostId).eq("discount_code", code);
  if (saved.error) throw saved.error;
  return { ok: true };
}
