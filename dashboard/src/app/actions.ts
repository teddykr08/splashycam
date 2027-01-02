"use server";

/**
 * Server actions for the pre-launch page. They run only on the server and write
 * with the service-role client; the browser never talks to Supabase directly.
 */
import { redirect } from "next/navigation";
import { GAME_CODE, REP_FALLBACK_CODE } from "@/lib/attribution";
import { boxesLive, hostCodesLive, repDiscountsLive } from "@/lib/flags";
import { checkSoldOut } from "@/lib/inventory";
import { syncRepCode } from "@/lib/host-codes";
import { findHostByCode } from "@/lib/host-data";
import {
  isBot,
  optionalInstagram,
  parseReservation,
  schoolKey,
  type FieldErrors,
  type ReservationField,
} from "@/lib/launch";
import { createRep } from "@/lib/reps";
import { loadBoxProgress } from "@/lib/school-box";
import type { Delivery } from "@/lib/rules";
import { cartPermalink, deliveryOptions, MAX_QUANTITY, parseQuantity, readStoreConfig } from "@/lib/store";
import { newBuyerKey } from "@/lib/buyer-link";
import { parseForName } from "@/lib/shopify";
import { createAdminClient } from "@/lib/supabase/admin";

const UNIQUE_VIOLATION = "23505";

export type RepSignupState =
  | { status: "idle" }
  | { status: "error"; message: string; field?: "code" | "instagram"; values: { code: string; instagram: string } }
  | { status: "done"; code: string; slug: string; token: string };

/**
 * /hosts: anyone can become a rep on the spot. Same code rules as /admin
 * (createRep). Bots get an error and nothing is saved.
 */
export async function signUpAsRep(_prev: RepSignupState, fd: FormData): Promise<RepSignupState> {
  const values = { code: String(fd.get("code") ?? "").slice(0, 60), instagram: String(fd.get("instagram") ?? "").slice(0, 200) };
  if (isBot(fd)) return { status: "error", message: "Something went wrong. Try again in a minute.", values };
  const instagram = optionalInstagram(values.instagram);
  if (instagram === false) return { status: "error", field: "instagram", message: "That Instagram username doesn't look right.", values };
  try {
    const db = createAdminClient();
    const rep = await createRep(db, values.code, instagram);
    if (!rep.ok) return { status: "error", field: "code", message: rep.message, values };
    await syncRepCode(db, rep.id); // HOST_CODES on + a token: make the Shopify discount
    return { status: "done", code: rep.code, slug: rep.slug, token: rep.token };
  } catch (error) {
    console.error("[signUpAsRep]", error);
    return { status: "error", message: "Something went wrong. Try again in a minute.", values };
  }
}

export type ReserveState =
  | { status: "idle" }
  | { status: "done"; already: boolean }
  | {
      status: "error";
      message: string;
      errors?: FieldErrors<ReservationField>;
      values?: Partial<Record<ReservationField, string>>;
    };

const RESERVE_FIELDS: ReservationField[] = ["name", "instagram", "email", "school", "delivery"];

/**
 * The free reservation on "/". The host code comes from a hidden field, but the
 * host (and so the school and whether School box is allowed) is looked up again
 * here, never trusted from the form.
 */
export async function reserve(_prev: ReserveState, fd: FormData): Promise<ReserveState> {
  if (isBot(fd)) return { status: "done", already: false };
  const values = Object.fromEntries(RESERVE_FIELDS.map((k) => [k, String(fd.get(k) ?? "").slice(0, 200)]));

  try {
    const host = await findHostByCode(fd.get("host"));
    const parsed = parseReservation(fd, { hostSchool: host?.school ?? null, options: deliveryOptions(false, false) });
    if (!parsed.ok) return { status: "error", message: "Check the highlighted fields.", errors: parsed.errors, values };

    const db = createAdminClient();
    // One per Instagram handle per school, with the school matched loosely
    // ("Lincoln HS" = "Lincoln High School"). The unique index backs up exact repeats.
    // "_" is a wildcard in ILIKE and allowed in handles, so escape it.
    const same = await db.from("reservations").select("school").ilike("instagram", parsed.data.instagram.replace(/_/g, "\\_"));
    if (same.error) throw same.error;
    const key = schoolKey(parsed.data.school);
    if ((same.data ?? []).some((r) => schoolKey(r.school) === key)) return { status: "done", already: true };

    const { error } = await db
      .from("reservations")
      .insert({ ...parsed.data, host_id: host?.id ?? null, host_code: host?.code ?? null });
    // Same Instagram handle at the same school: they're already reserved.
    if (error?.code === UNIQUE_VIOLATION) return { status: "done", already: true };
    if (error) throw error;
    return { status: "done", already: false };
  } catch (error) {
    console.error("[reservations]", error);
    return { status: "error", message: "Something went wrong. Try again in a minute.", values };
  }
}

export type CheckoutState = { status: "idle" } | { status: "error"; message: string };

/** The buy flow: validate, then send them to Shopify checkout via a cart permalink. */
export async function startCheckout(_prev: CheckoutState, fd: FormData): Promise<CheckoutState> {
  const live = boxesLive();
  const config = readStoreConfig(process.env, live);
  if (!config) return { status: "error", message: "The store isn't open yet." };
  if (await checkSoldOut(config)) return { status: "error", message: "Sold out. Refresh the page to join the waitlist." };

  const quantity = parseQuantity(fd.get("quantity"));
  if (!quantity) return { status: "error", message: `Pick a quantity from 1 to ${MAX_QUANTITY}.` };

  let host;
  try {
    host = await findHostByCode(fd.get("host"));
  } catch (error) {
    console.error("[checkout]", error);
    return { status: "error", message: "Something went wrong. Try again in a minute." };
  }
  let boxOpen = false;
  try {
    boxOpen = live && !!host && (await loadBoxProgress(createAdminClient(), host)) !== null;
  } catch (error) {
    console.error("[checkout box]", error);
  }
  const options = deliveryOptions(boxOpen, live);
  const picked = String(fd.get("delivery") ?? "") as Delivery;
  // The box closed while they were on the page: don't quietly switch them to a different price.
  if (picked === "box" && !boxOpen) return { status: "error", message: "That school box just closed. Refresh the page to see what's open." };
  const delivery = options.length === 1 ? options[0] : options.includes(picked) ? picked : null;
  if (!delivery) return { status: "error", message: "Pick School box or Ship to me." };

  const forName = delivery === "box" ? parseForName(fd.get("for")) : null;
  if (delivery === "box" && !forName) return { status: "error", message: "Add the name of the person it's for, so your host knows who to give it to." };

  const repCode = hostCodesLive() && repDiscountsLive() && host?.discount_code ? (host.shopify_discount_id ? host.discount_code : REP_FALLBACK_CODE) : null;
  const discountCode = repCode ?? (fd.get("game") === "1" && !host ? GAME_CODE : null);
  redirect(cartPermalink(config, delivery, quantity, host?.code ?? null, discountCode, forName, newBuyerKey()));
}
