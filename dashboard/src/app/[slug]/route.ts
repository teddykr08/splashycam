/**
 * Rep vanity links: splashycam.shop/<slug> (e.g. /ontario). Counts the visit
 * and sends them to /buy with the rep attached (?host=<their host code>), where
 * checkout adds the host attribute and their discount code. Unknown slugs go
 * to the home page. Real routes (/buy, /hosts, /admin, …) win over this one.
 */
import { NextResponse, type NextRequest } from "next/server";
import { visitRedirect } from "@/lib/reps";
import { createAdminClient } from "@/lib/supabase/admin";

export async function GET(request: NextRequest, { params }: RouteContext<"/[slug]">) {
  const { slug } = await params;
  let to = "/";
  try {
    to = await visitRedirect(createAdminClient(), slug, request.headers.get("user-agent"));
  } catch (error) {
    // Never strand a buyer on an error page: the store still works without the rep.
    console.error("[rep link]", slug, error);
  }
  const res = NextResponse.redirect(new URL(to, request.url), 307);
  res.headers.set("cache-control", "no-store"); // every visit reaches us (and counts)
  return res;
}
