/**
 * /depop (or /depop?host=<host code>): counts the tap and opens our Depop
 * listing. No listing saved in /admin: the buy page.
 */
import { NextResponse, type NextRequest } from "next/server";
import { loadDepopLink } from "@/lib/depop";
import { findHostByCode } from "@/lib/host-data";
import { isPreviewBot } from "@/lib/reps";
import { createAdminClient } from "@/lib/supabase/admin";

export async function GET(request: NextRequest) {
  let to: string | URL = new URL("/buy", request.url);
  try {
    const db = createAdminClient();
    const link = await loadDepopLink(db);
    if (link) {
      to = link;
      if (!isPreviewBot(request.headers.get("user-agent"))) {
        const host = await findHostByCode(request.nextUrl.searchParams.get("host"));
        const { error } = await db.from("depop_taps").insert({ host_id: host?.id ?? null });
        if (error) throw error;
      }
    }
  } catch (error) {
    console.error("[depop]", error); // counting never stops someone from buying
  }
  const res = NextResponse.redirect(to, 307);
  res.headers.set("cache-control", "no-store");
  return res;
}
