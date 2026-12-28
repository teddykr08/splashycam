"use server";

/** Admin actions. Every one checks the admin session first. */
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireAdmin, signIn, signOut } from "@/lib/admin-auth";
import { syncRepCode } from "@/lib/host-codes";
import { optionalInstagram } from "@/lib/launch";
import {
  createRep,
  deleteRep,
  isCustomSlug,
  parseRepCode,
  parseSlug,
  recordPayout,
  slugAfterCodeChange,
  uniqueClash,
} from "@/lib/reps";
import { parseBoxForm } from "@/lib/school-box";
import { createAdminClient } from "@/lib/supabase/admin";

const UNIQUE_VIOLATION = "23505";
const done = () => revalidatePath("/admin");
const text = (fd: FormData, k: string) => String(fd.get(k) ?? "").trim();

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

const syncCode = (hostId: string) => syncRepCode(createAdminClient(), hostId);

export type AddRepState = { status: "idle" } | { status: "error"; message: string } | { status: "done"; message: string };

/** Add a rep from just their code (+ optional Instagram). The slug is the code in lowercase. */
export async function addRep(_prev: AddRepState, fd: FormData): Promise<AddRepState> {
  await requireAdmin();
  const instagram = optionalInstagram(text(fd, "instagram"));
  if (instagram === false) return { status: "error", message: "That Instagram username doesn't look right." };
  const rep = await createRep(createAdminClient(), text(fd, "code"), instagram);
  if (!rep.ok) return { status: "error", message: rep.message };
  const shopifyError = await syncCode(rep.id);
  done();
  return {
    status: "done",
    message: `Added ${rep.code}: splashycam.shop/${rep.slug}${shopifyError ? ` (not in Shopify yet: ${shopifyError})` : ""}.`,
  };
}

/**
 * Change a rep's slug by hand. From then on it stays put when the code changes,
 * unless it's set back to exactly what the code would give. Bad or taken slugs
 * are ignored (the old one stays).
 */
export async function setSlug(hostId: string, fd: FormData) {
  await requireAdmin();
  const slug = parseSlug(text(fd, "slug"));
  if (!slug) return;
  const db = createAdminClient();
  const cur = await db.from("hosts").select("discount_code, slug").eq("id", hostId).single();
  if (cur.error) throw cur.error;
  if (cur.data.slug === slug) return;
  const { error } = await db.from("hosts").update({ slug, slug_custom: isCustomSlug(cur.data.discount_code, slug) }).eq("id", hostId);
  if (error && error.code !== UNIQUE_VIOLATION) throw error;
  done();
}

/**
 * Change a rep's code. Their slug follows it (ONTARIO2 → /ontario2) unless the
 * slug was edited by hand, or the new slug is a page or another rep's. The new
 * code needs its own Shopify discount, so the stored Shopify id is cleared and
 * (HOST_CODES on + a token set) a new one is made. The old code's discount
 * stays in Shopify until you delete it there.
 */
export async function setCode(hostId: string, fd: FormData) {
  await requireAdmin();
  const code = parseRepCode(text(fd, "code"));
  if (!code) return;
  const db = createAdminClient();
  const cur = await db.from("hosts").select("discount_code, slug_custom").eq("id", hostId).single();
  if (cur.error) throw cur.error;
  if (cur.data.discount_code !== code) {
    const patch = { discount_code: code, shopify_discount_id: null };
    const slug = slugAfterCodeChange(cur.data, code);
    let { error } = await db.from("hosts").update(slug ? { ...patch, slug } : patch).eq("id", hostId);
    // The matching slug belongs to another rep: change the code, keep the slug.
    if (slug && error?.code === UNIQUE_VIOLATION && uniqueClash(error) === "slug") {
      ({ error } = await db.from("hosts").update(patch).eq("id", hostId));
    }
    if (error?.code === UNIQUE_VIOLATION) return; // code taken by another rep
    if (error) throw error;
  }
  await syncCode(hostId); // also retries a code that isn't in Shopify yet
  done();
}

/** Change (or clear) a rep's Instagram username. Junk is ignored. */
export async function setInstagram(hostId: string, fd: FormData) {
  await requireAdmin();
  const instagram = optionalInstagram(text(fd, "instagram"));
  if (instagram === false) return;
  const { error } = await createAdminClient().from("hosts").update({ instagram }).eq("id", hostId);
  if (error) throw error;
  done();
}

/** For a code made by hand in Shopify: say so, and the site starts using it. */
export async function codeIsInShopify(hostId: string) {
  await requireAdmin();
  const { error } = await createAdminClient().from("hosts").update({ shopify_discount_id: "by-hand" }).eq("id", hostId).is("shopify_discount_id", null);
  if (error) throw error;
  done();
}

// ---------------------------------------------------------------- school box

export type BoxFormState = { message: string | null };

/** Turn on a rep's School box (or change its school / game date). */
export async function turnBoxOn(hostId: string, _prev: BoxFormState, fd: FormData): Promise<BoxFormState> {
  await requireAdmin();
  const parsed = parseBoxForm(text(fd, "school"), text(fd, "game"), new Date());
  if (!parsed.ok) return { message: parsed.message };
  const { error } = await createAdminClient()
    .from("hosts")
    .update({ boxes_enabled: true, school: parsed.school, game_starts_at: parsed.gameStartsAt })
    .eq("id", hostId);
  if (error) throw error;
  done();
  return { message: null };
}

/** Stop taking box orders. Orders already in the box stay there until it ships. */
export async function turnBoxOff(hostId: string) {
  await requireAdmin();
  const { error } = await createAdminClient().from("hosts").update({ boxes_enabled: false }).eq("id", hostId);
  if (error) throw error;
  done();
}

/** The box went out: it's closed for good, and no more orders join it. */
export async function markBoxShipped(boxId: string) {
  await requireAdmin();
  const db = createAdminClient();
  const box = await db.from("boxes").select("host_id").eq("id", boxId).eq("status", "open").maybeSingle();
  if (box.error) throw box.error;
  if (!box.data) return;
  const off = await db.from("hosts").update({ boxes_enabled: false }).eq("id", box.data.host_id);
  if (off.error) throw off.error;
  const { error } = await db.from("boxes").update({ status: "shipped", shipped_at: new Date().toISOString() }).eq("id", boxId);
  if (error) throw error;
  done();
}

/** Records a payout of what the rep is owed right now (what each unit earned − paid so far). */
export async function markPaid(hostId: string) {
  await requireAdmin();
  await recordPayout(createAdminClient(), hostId, new Date());
  done();
}

export type DeleteRepState = { message: string | null };

/** Delete a rep with no sales (see deleteRep). Their link stops working. */
export async function removeRep(hostId: string): Promise<DeleteRepState> {
  await requireAdmin();
  const res = await deleteRep(createAdminClient(), hostId);
  if (!res.ok) return { message: res.message };
  done();
  return { message: null };
}
