"use server";

/** Admin actions. Every one checks the admin session first. */
import { randomInt } from "node:crypto";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireAdmin, signIn, signOut } from "@/lib/admin-auth";
import { makeHostCode } from "@/lib/admin-view";
import { hostCodesLive } from "@/lib/flags";
import { shopifyCodesConfigured, syncShopifyDiscount } from "@/lib/host-codes";
import { parseRepCode, parseSlug, recordPayout, RESERVED_SLUGS } from "@/lib/reps";
import { createAdminClient } from "@/lib/supabase/admin";

const UNIQUE_VIOLATION = "23505";
const done = () => revalidatePath("/admin");
const text = (fd: FormData, k: string) => String(fd.get(k) ?? "").trim();
const SLUG_HELP = "Slug: 2-40 lowercase letters, numbers or dashes (not a page name like buy or admin).";
const CODE_HELP = "Code: 2-30 letters, numbers, - or _.";

// ---------------------------------------------------------------- session

export type LoginState = { error: string | null };

export async function login(_prev: LoginState, fd: FormData): Promise<LoginState> {
  const ok = await signIn(String(fd.get("password") ?? ""));
  if (!ok) {
    await new Promise((r) => setTimeout(r, 1000)); // slow down guessing
    return { error: "Wrong password." };
  }
  redirect("/admin");
}

export async function logout() {
  await signOut();
  redirect("/admin/login");
}

// ---------------------------------------------------------------- reps

/**
 * Shopify discount for the rep's code, only with HOST_CODES on and an Admin API
 * token set; otherwise the code text is just saved. Never blocks saving.
 */
async function syncCode(hostId: string): Promise<string | null> {
  if (!hostCodesLive() || !shopifyCodesConfigured()) return null;
  const made = await syncShopifyDiscount(createAdminClient(), hostId).catch((e: unknown) => ({
    ok: false as const,
    message: e instanceof Error ? e.message : "failed",
  }));
  if (made.ok) return null;
  console.error("[rep code]", hostId, made.message);
  return made.message;
}

/** Which unique column a 23505 was about. */
const clash = (e: { message: string; details?: string | null }) => {
  const s = `${e.message} ${e.details ?? ""}`;
  return /slug/.test(s) ? "slug" : /discount_code/.test(s) ? "code" : /\bcode\b/.test(s) ? "hostcode" : "other";
};

export type AddRepState = { status: "idle" } | { status: "error"; message: string } | { status: "done"; message: string };

export async function addRep(_prev: AddRepState, fd: FormData): Promise<AddRepState> {
  await requireAdmin();
  const name = text(fd, "name");
  const school = text(fd, "school");
  const slug = parseSlug(text(fd, "slug"));
  const code = parseRepCode(text(fd, "code"));
  if (!name || name.length > 100) return { status: "error", message: "Add their name." };
  if (!school || school.length > 120) return { status: "error", message: "Add their school." };
  if (!slug) return { status: "error", message: RESERVED_SLUGS.has(text(fd, "slug").toLowerCase()) ? "That slug is a page on the site." : SLUG_HELP };
  if (!code) return { status: "error", message: CODE_HELP };

  const db = createAdminClient();
  for (let attempt = 0; attempt < 5; attempt++) {
    // hosts.code: the internal id carried in the "host" cart attribute.
    const { data, error } = await db
      .from("hosts")
      .insert({ name, school, slug, discount_code: code, code: makeHostCode(school, randomInt), boxes_enabled: false })
      .select("id")
      .single();
    if (!error) {
      const shopifyError = await syncCode(data.id);
      done();
      return {
        status: "done",
        message: `Added ${name}: splashycam.shop/${slug}, code ${code}${shopifyError ? ` (not in Shopify yet: ${shopifyError})` : ""}.`,
      };
    }
    if (error.code !== UNIQUE_VIOLATION) {
      console.error("[addRep]", error);
      return { status: "error", message: "Couldn't save. Try again." };
    }
    const which = clash(error);
    if (which === "slug") return { status: "error", message: `Another rep already has /${slug}.` };
    if (which === "code") return { status: "error", message: `Another rep already has code ${code}.` };
    // internal host code collision: draw another
  }
  return { status: "error", message: "Couldn't save. Try again." };
}

/** Change a rep's vanity slug. Bad or taken slugs are ignored (the old one stays). */
export async function setSlug(hostId: string, fd: FormData) {
  await requireAdmin();
  const slug = parseSlug(text(fd, "slug"));
  if (!slug) return;
  const { error } = await createAdminClient().from("hosts").update({ slug }).eq("id", hostId);
  if (error && error.code !== UNIQUE_VIOLATION) throw error;
  done();
}

/**
 * Change a rep's discount code. The new code needs its own Shopify discount, so
 * the stored Shopify id is cleared and (HOST_CODES on) a new one is made. The
 * old code's discount stays in Shopify until you delete it there.
 */
export async function setCode(hostId: string, fd: FormData) {
  await requireAdmin();
  const code = parseRepCode(text(fd, "code"));
  if (!code) return;
  const db = createAdminClient();
  const cur = await db.from("hosts").select("discount_code").eq("id", hostId).single();
  if (cur.error) throw cur.error;
  if (cur.data.discount_code !== code) {
    const { error } = await db.from("hosts").update({ discount_code: code, shopify_discount_id: null }).eq("id", hostId);
    if (error?.code === UNIQUE_VIOLATION) return;
    if (error) throw error;
  }
  await syncCode(hostId); // also retries a code that isn't in Shopify yet
  done();
}

/** Records a payout of what the rep is owed right now (units × $2.50 − paid so far). */
export async function markPaid(hostId: string) {
  await requireAdmin();
  await recordPayout(createAdminClient(), hostId, new Date());
  done();
}
