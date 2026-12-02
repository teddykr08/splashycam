/**
 * Server-only: create a host's Shopify discount code and save it on the host.
 * Called from /admin when a host is added (and from the "create code" button
 * for hosts that don't have one yet). Only while HOST_CODES is on.
 */
import { discountCodeFor } from "./attribution";
import { createHostDiscount, readAdminConfig } from "./shopify-admin";
import type { Db } from "./supabase/admin";

export type EnsureCodeResult = { ok: true; code: string } | { ok: false; message: string };

export async function ensureHostDiscount(
  db: Db,
  hostId: string,
  env: Record<string, string | undefined> = process.env,
  fetchImpl: typeof fetch = fetch,
  randomDigits: () => string = () => String(Math.floor(Math.random() * 90) + 10),
): Promise<EnsureCodeResult> {
  const host = await db.from("hosts").select("id, name, code, instagram, discount_code").eq("id", hostId).single();
  if (host.error) throw host.error;
  if (host.data.discount_code) return { ok: true, code: host.data.discount_code };

  const admin = readAdminConfig(env);
  if (!admin.ok) return { ok: false, message: admin.reason };
  const variantId = env.SHOPIFY_VARIANT_SHIP_TO_ME?.trim() ?? "";
  if (!/^\d+$/.test(variantId)) return { ok: false, message: "SHOPIFY_VARIANT_SHIP_TO_ME isn't set" };

  // Their handle in caps; if Shopify (or another host) already has it, add 2 digits.
  for (let attempt = 0; attempt < 4; attempt++) {
    const code = discountCodeFor(host.data, attempt === 0 ? "" : randomDigits());
    const clash = await db.from("hosts").select("id").eq("discount_code", code).maybeSingle();
    if (clash.error) throw clash.error;
    if (clash.data) continue;

    let created;
    try {
      created = await createHostDiscount(
        admin.config,
        { code, hostName: host.data.name, hostCode: host.data.code, variantId, startsAt: new Date() },
        fetchImpl,
      );
    } catch (error) {
      console.error("[host code]", error);
      return { ok: false, message: error instanceof Error ? error.message : "Shopify request failed" };
    }
    if (!created.ok) {
      if (created.taken) continue;
      return { ok: false, message: created.message };
    }

    const saved = await db
      .from("hosts")
      .update({ discount_code: code, shopify_discount_id: created.id })
      .eq("id", hostId)
      .is("discount_code", null);
    if (saved.error) {
      console.error("[host code] created in Shopify but not saved", code, created.id, saved.error);
      return { ok: false, message: `Created ${code} in Shopify but couldn't save it here. Add it to the host by hand.` };
    }
    return { ok: true, code };
  }
  return { ok: false, message: "Every code tried was taken. Try again." };
}
