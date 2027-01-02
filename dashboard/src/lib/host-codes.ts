/**
 * Server-only: make sure a rep's discount code (typed in /admin) exists in
 * Shopify as "$2 off Ship to me", and remember its Shopify id. Only while
 * HOST_CODES is on AND Admin API credentials are set. Without credentials it
 * does nothing (codes are made by hand in Shopify; the code text is all we
 * need). A code that's already in Shopify is adopted.
 */
import { hostCodesLive, repDiscountsLive } from "./flags";
import { createHostDiscount, findDiscountIdByCode, readAdminConfig } from "./shopify-admin";
import type { Db } from "./supabase/admin";

/** True when an Admin API token (or client id + secret) for the store is set. */
export function shopifyCodesConfigured(env: Record<string, string | undefined> = process.env): boolean {
  return readAdminConfig(env).ok;
}

/**
 * After a rep is added or their code changes: the Shopify discount, only with
 * HOST_CODES on and a token set; otherwise nothing. Never throws, so it can't
 * block saving. Returns an error message, or null.
 */
export async function syncRepCode(db: Db, hostId: string): Promise<string | null> {
  if (!hostCodesLive() || !repDiscountsLive() || !shopifyCodesConfigured()) return null;
  const made = await syncShopifyDiscount(db, hostId).catch((e: unknown) => ({
    ok: false as const,
    message: e instanceof Error ? e.message : "failed",
  }));
  if (made.ok) return null;
  console.error("[rep code]", hostId, made.message);
  return made.message;
}

export type SyncCodeResult = { ok: true; skipped?: true } | { ok: false; message: string };

export async function syncShopifyDiscount(
  db: Db,
  hostId: string,
  env: Record<string, string | undefined> = process.env,
  fetchImpl: typeof fetch = fetch,
): Promise<SyncCodeResult> {
  const admin = readAdminConfig(env);
  if (!admin.ok) return { ok: true, skipped: true }; // no token: never call Shopify
  const host = await db.from("hosts").select("id, name, code, discount_code, shopify_discount_id").eq("id", hostId).single();
  if (host.error) throw host.error;
  const code = host.data.discount_code;
  if (!code || host.data.shopify_discount_id) return { ok: true };

  const variantId = env.SHOPIFY_VARIANT_SHIP_TO_ME?.trim() ?? "";
  if (!/^\d+$/.test(variantId)) return { ok: false, message: "SHOPIFY_VARIANT_SHIP_TO_ME isn't set" };

  let id: string | null;
  try {
    const created = await createHostDiscount(
      admin.config,
      { code, hostName: host.data.name ?? code, hostCode: host.data.code, variantId, startsAt: new Date() },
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
