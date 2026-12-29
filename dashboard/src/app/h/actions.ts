"use server";

/**
 * Host dashboard actions. The host is identified only by their secret token;
 * every write is checked against that host's id.
 */
import { revalidatePath } from "next/cache";
import { findHostByToken } from "@/lib/host-data";
import { closeBoxOffer, parseShipTo } from "@/lib/school-box";
import { editFlags, NOT_GIVEN } from "@/lib/settle";
import type { Json } from "@/lib/database.types";
import { createAdminClient } from "@/lib/supabase/admin";

// ---------------------------------------------------------------- school box

export type BoxAcceptState = { message: string | null; values?: Record<string, string> };

/** The rep says yes to the box we turned on, with an address. From then on buyers see it. */
export async function acceptBox(token: string, _prev: BoxAcceptState, fd: FormData): Promise<BoxAcceptState> {
  const values = Object.fromEntries(["name", "address1", "address2", "city", "state", "zip"].map((k) => [k, String(fd.get(k) ?? "").slice(0, 120)]));
  const parsed = parseShipTo((k) => values[k] ?? "");
  if (!parsed.ok) return { message: parsed.message, values };
  try {
    const host = await findHostByToken(token);
    if (!host || !host.boxes_enabled) return { message: "Your school box isn't on right now. DM us and we'll fix it.", values };
    const { error } = await createAdminClient().from("hosts").update({ ship_to: parsed.shipTo as unknown as Json }).eq("id", host.id);
    if (error) throw error;
  } catch (err) {
    console.error("[box accept]", err);
    return { message: "Something went wrong. Try again in a minute.", values };
  }
  revalidatePath(`/h/${token}`);
  return { message: null };
}

/** The rep says no thanks, before anyone could order. */
export async function declineBox(token: string) {
  const host = await findHostByToken(token);
  if (!host || !host.boxes_enabled || host.ship_to != null) return;
  await closeBoxOffer(createAdminClient(), host.id);
  revalidatePath(`/h/${token}`);
}

/** "It's here": the box arrived, so the rep can start handing them out. */
export async function boxArrived(token: string, boxId: string) {
  const host = await findHostByToken(token);
  if (!host) return;
  const { error } = await createAdminClient()
    .from("boxes")
    .update({ delivered_at: new Date().toISOString() })
    .eq("id", boxId)
    .eq("host_id", host.id)
    .eq("status", "shipped")
    .is("delivered_at", null);
  if (error) throw error;
  revalidatePath(`/h/${token}`);
}

/**
 * The rep marks a person: gave it to them, or didn't. "gave" is a yes for the
 * buyer too, until the buyer says no; the rep can't touch it after that.
 */
export async function markHandoff(token: string, orderId: string, say: "gave" | "didnt" | "undo") {
  const host = await findHostByToken(token);
  if (!host) return;
  const db = createAdminClient();
  const { data: order, error } = await db
    .from("orders")
    .select("id, shipping, handed_off_at, buyer_response, flag, status, created_at")
    .eq("id", orderId)
    .eq("host_id", host.id)
    .eq("shipping", "box")
    .maybeSingle();
  if (error) throw error;
  if (!order || order.status === "cancelled" || order.buyer_response === "no") return;
  const saved = await db
    .from("orders")
    .update({
      handed_off_at: say === "gave" ? new Date().toISOString() : null,
      flag: editFlags(order.flag, say === "didnt" ? [NOT_GIVEN] : [], [NOT_GIVEN]),
    })
    .eq("id", order.id)
    .eq("host_id", host.id)
    .neq("buyer_response", "no");
  if (saved.error) throw saved.error;
  revalidatePath(`/h/${token}`);
}
