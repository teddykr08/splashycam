/**
 * Shopify webhook helpers: signature check and order parsing. Pure functions,
 * no network or database, so they're unit-tested in shopify.test.ts.
 *
 * The mount is one product with one option, spelled exactly:
 *   Delivery: "School box" | "Ship to me"
 * so a line's variant_title is "School box" or "Ship to me", and quantity is the
 * number of units. Old two-option titles ("2 / School box") still parse during
 * the switchover (units = pack × quantity) and are flagged "old_variant".
 * The host code arrives as the cart attribute "host" (order.note_attributes).
 */
import { createHmac, timingSafeEqual } from "node:crypto";
import type { Delivery } from "./rules";
import { normalizeDiscountCodes } from "./attribution";
import { parseBuyerKey } from "./buyer-link";
import { FOR_ATTRIBUTE, HOST_ATTRIBUTE, HOST_CODE, PAGE_ATTRIBUTE, VARIANT_TITLES } from "./variants";

export { HOST_ATTRIBUTE };
const DELIVERY_VALUES: Record<string, Delivery> = Object.fromEntries(
  Object.entries(VARIANT_TITLES).map(([delivery, title]) => [title, delivery as Delivery]),
);

/**
 * True when `hmacHeader` (X-Shopify-Hmac-Sha256) is the base64 HMAC-SHA256 of the
 * exact raw request body with the app's secret. Constant-time comparison.
 */
export function verifyShopifyHmac(rawBody: string, hmacHeader: string | null, secret: string): boolean {
  if (!hmacHeader || !secret) return false;
  const expected = createHmac("sha256", secret).update(rawBody, "utf8").digest();
  let given: Buffer;
  try {
    given = Buffer.from(hmacHeader, "base64");
  } catch {
    return false;
  }
  return given.length === expected.length && timingSafeEqual(given, expected);
}

// The parts of Shopify's order payload we read. Everything optional: Shopify
// omits fields, and protected customer data can be stripped.
interface NameValue {
  name?: string;
  value?: unknown;
}
interface ShopifyAddress {
  name?: string | null;
  first_name?: string | null;
  last_name?: string | null;
  address1?: string | null;
  address2?: string | null;
  city?: string | null;
  province_code?: string | null;
  zip?: string | null;
  country_code?: string | null;
  phone?: string | null;
}
export interface ShopifyOrder {
  id?: number | string;
  email?: string | null;
  contact_email?: string | null;
  current_subtotal_price?: string | null;
  subtotal_price?: string | null;
  /** Line items before discounts. */
  total_line_items_price?: string | null;
  discount_codes?: { code?: string | null }[] | null;
  note_attributes?: NameValue[] | null;
  customer?: { first_name?: string | null; last_name?: string | null; email?: string | null } | null;
  shipping_address?: ShopifyAddress | null;
  line_items?: {
    variant_title?: string | null;
    quantity?: number;
    properties?: NameValue[] | null;
  }[];
}

export interface ParsedOrder {
  shopifyOrderId: string;
  units: number;
  delivery: Delivery;
  hostCode: string | null;
  /** Discount codes used at checkout, uppercased (a host code among them credits that host). */
  discountCodes: string[];
  paidCents: number;
  /** Before discounts: quantity × unit price if nothing's off. */
  listCents: number;
  buyerName: string;
  buyerEmail: string;
  shipTo: ShopifyAddress | null;
  /** The key of their order page. */
  buyerKey: string | null;
  /** Problems worth the owner's attention, e.g. "check_items", "old_variant". */
  flags: string[];
}

/**
 * Reads a line's variant title: "School box" / "Ship to me" (pack 1), or an old
 * two-option title like "2 / School box" (pack 2, old = true).
 */
export function parseVariantTitle(title: string | null | undefined): { pack: number; delivery: Delivery; old: boolean } | null {
  if (!title) return null;
  const parts = title.split(" / ").map((p) => p.trim());
  const delivery = parts.map((p) => DELIVERY_VALUES[p]).find(Boolean);
  if (!delivery) return null;
  if (parts.length === 1) return { pack: 1, delivery, old: false };
  const pack = parts.find((p) => /^[1-4]$/.test(p));
  return pack && parts.length === 2 ? { pack: Number(pack), delivery, old: true } : null;
}

/** "Who's it for?" on a school box: 2 to 60 characters with a letter in it, or null. */
export function parseForName(raw: unknown): string | null {
  const name = String(raw ?? "").trim().replace(/\s+/g, " ").slice(0, 60);
  return name.length >= 2 && /\p{L}/u.test(name) ? name : null;
}

/**
 * Turns an order webhook payload into what we store, or null if the order has
 * no mount in it (e.g. only a gift card). One order = one row; units = the
 * line's quantity. If there are several mount lines (both variants in one
 * order), the first line is used and the order is flagged "check_items".
 */
export function parseOrder(order: ShopifyOrder): ParsedOrder | null {
  const lines = (order.line_items ?? [])
    .map((line) => ({ line, variant: parseVariantTitle(line.variant_title) }))
    .filter((x) => x.variant !== null);
  if (lines.length === 0 || order.id === undefined) return null;

  const flags: string[] = [];
  if (lines.length > 1) flags.push("check_items");

  const { line, variant } = lines[0];
  if (variant!.old) flags.push("old_variant");
  const quantity = Number.isInteger(line.quantity) && line.quantity! > 0 ? line.quantity! : 1;
  const rawHost = String(findValue(order.note_attributes, HOST_ATTRIBUTE) ?? "").trim().toUpperCase();
  const hostCode = HOST_CODE.test(rawHost) ? rawHost : null;
  if (rawHost && !hostCode) flags.push("bad_host_code");

  const ship = order.shipping_address ?? null;
  // School box: the name they typed on our page beats the one on the card, which can be a parent's.
  const typed = variant!.delivery === "box" ? parseForName(findValue(order.note_attributes, FOR_ATTRIBUTE)) : null;
  const name =
    typed ||
    ship?.name ||
    [ship?.first_name, ship?.last_name].filter(Boolean).join(" ") ||
    [order.customer?.first_name, order.customer?.last_name].filter(Boolean).join(" ") ||
    "Unknown";

  return {
    shopifyOrderId: String(order.id),
    units: variant!.pack * quantity,
    delivery: variant!.delivery,
    hostCode,
    discountCodes: normalizeDiscountCodes((order.discount_codes ?? []).map((d) => d?.code)),
    paidCents: toCents(order.current_subtotal_price ?? order.subtotal_price),
    listCents: toCents(order.total_line_items_price ?? order.current_subtotal_price ?? order.subtotal_price),
    buyerName: name,
    buyerEmail: order.email || order.contact_email || order.customer?.email || "",
    shipTo: ship,
    buyerKey: parseBuyerKey(findValue(order.note_attributes, PAGE_ATTRIBUTE)),
    flags,
  };
}

function findValue(list: NameValue[] | null | undefined, name: string): unknown {
  return list?.find((x) => x.name === name)?.value;
}

/** "18.90" → 1890. Missing or unreadable → 0. */
export function toCents(price: string | null | undefined): number {
  const n = Number(price);
  return Number.isFinite(n) ? Math.round(n * 100) : 0;
}
