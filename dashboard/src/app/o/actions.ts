"use server";

/** Buyer "did you get it?" answer. The key in their link is checked on every save. */
import { revalidatePath } from "next/cache";
import { loadBuyerViews } from "@/lib/buyer-data";
import { parseBuyerKey } from "@/lib/buyer-link";
import { editFlags, SORTED } from "@/lib/settle";
import { createAdminClient } from "@/lib/supabase/admin";

export type GotItState = { status: "idle" | "saved" } | { status: "error"; message: string };

export async function answerGotIt(rawKey: string, orderId: string, _prev: GotItState, fd: FormData): Promise<GotItState> {
  const answer = String(fd.get("answer") ?? "");
  if (answer !== "yes" && answer !== "no") return { status: "error", message: "pick yes or no." };
  const key = parseBuyerKey(rawKey);
  if (!key) return { status: "error", message: "this link isn't valid." };

  try {
    const order = (await loadBuyerViews(key)).find((v) => v.id === orderId);
    if (!order?.canConfirm) return { status: "error", message: "we can't take an answer on this one yet." };
    const db = createAdminClient();
    const cur = await db.from("orders").select("flag, buyer_response").eq("id", orderId).single();
    if (cur.error) throw cur.error;
    // A new "no" goes back on our list, even if an old one was sorted out.
    const flag = answer === "no" && cur.data.buyer_response !== "no" ? editFlags(cur.data.flag, [], [SORTED]) : cur.data.flag;
    const { error } = await db
      .from("orders")
      .update({ buyer_response: answer, buyer_responded_at: new Date().toISOString(), flag })
      .eq("id", orderId)
      .eq("buyer_key", key)
      .neq("status", "cancelled");
    if (error) throw error;
    revalidatePath(`/o/${key}`);
    return { status: "saved" };
  } catch (err) {
    console.error("[got-it]", err);
    return { status: "error", message: "something went wrong. try again in a minute." };
  }
}
