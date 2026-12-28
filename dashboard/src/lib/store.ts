/**
 * The buy flow on "/": which delivery choices a visitor gets, the Shopify cart
 * permalink that sends them to checkout, prices and sold-out. Pure functions
 * (env and fetched JSON passed in), tested in store.test.ts. The site is the
 * storefront; Shopify is checkout only.
 *
 * Env vars (server only):
 *   STORE_OPEN=true                   shows the buy flow (anything else: reservations)
 *   SHOPIFY_VARIANT_SHIP_TO_ME=<id>   numeric variant id of "Ship to me" (required)
 *   SHOPIFY_PRODUCT_HANDLE=<handle>   product handle, for the sold-out check
 *   SHOPIFY_STORE_DOMAIN=<domain>     optional, default nki1un-ai.myshopify.com
 *   BOXES_LIVE=false                  hides every School box (flags.ts)
 *   SHOPIFY_VARIANT_SCHOOL_BOX=<id>   optional, default DEFAULT_BOX_VARIANT
 */
import { boxTakingOrders, UNIT_PRICE_CENTS, type Delivery } from "./rules";
import { HOST_ATTRIBUTE } from "./variants";

export const MAX_QUANTITY = 10;
/** Scarcity line in the buy flow. No unit count: the drop size can change. */
export const FIRST_DROP_NOTE = "first drop is limited";
export const DEFAULT_STORE_DOMAIN = "nki1un-ai.myshopify.com";

/**
 * The $14.99 "School box" variant. Its own unlisted Shopify product (no shipping
 * address asked), so rep codes and SCOPE10 can't stack on the box price.
 */
export const DEFAULT_BOX_VARIANT = "69938553684197";

export interface HostForLink {
  code: string;
  school: string | null;
  boxes_enabled: boolean;
  game_starts_at: string | null;
}

/**
 * School box only while boxes are live, through a host link, and only while that
 * host's box takes orders. Everyone else gets Ship to me.
 */
export function deliveryOptions(host: Pick<HostForLink, "boxes_enabled" | "game_starts_at"> | null, boxesLive: boolean, now = new Date()): Delivery[] {
  return boxesLive && host && boxTakingOrders(host, now) ? ["box", "alone"] : ["alone"];
}

/** A whole number from 1 to MAX_QUANTITY, or null. */
export function parseQuantity(raw: unknown): number | null {
  const s = String(raw ?? "").trim();
  if (!/^\d{1,3}$/.test(s)) return null;
  const n = Number(s);
  return n >= 1 && n <= MAX_QUANTITY ? n : null;
}

export interface StoreConfig {
  domain: string;
  /** "box" only when boxes are live. */
  variants: { alone: string; box?: string };
  /** For the sold-out check; without it the buy button always shows. */
  productHandle: string | null;
}

const isId = (s: string) => /^\d+$/.test(s);

/**
 * The store config when the buy flow should show, else null: STORE_OPEN isn't
 * "true", or a needed variant id is missing (logged so it's obvious why).
 */
export function readStoreConfig(env: Record<string, string | undefined>, boxesLive: boolean): StoreConfig | null {
  if (env.STORE_OPEN?.trim().toLowerCase() !== "true") return null;
  const alone = env.SHOPIFY_VARIANT_SHIP_TO_ME?.trim() ?? "";
  const box = env.SHOPIFY_VARIANT_SCHOOL_BOX?.trim() || DEFAULT_BOX_VARIANT;
  if (!isId(alone)) {
    console.error("[store] STORE_OPEN is on but SHOPIFY_VARIANT_SHIP_TO_ME isn't a numeric variant id");
    return null;
  }
  if (boxesLive && !isId(box)) {
    console.error("[store] BOXES_LIVE is on but SHOPIFY_VARIANT_SCHOOL_BOX isn't a numeric variant id");
    return null;
  }
  const domain = env.SHOPIFY_STORE_DOMAIN?.trim() || DEFAULT_STORE_DOMAIN;
  const handle = env.SHOPIFY_PRODUCT_HANDLE?.trim() ?? "";
  return {
    domain,
    variants: boxesLive ? { alone, box } : { alone },
    productHandle: /^[a-z0-9-]+$/.test(handle) ? handle : null,
  };
}

/**
 * https://<domain>/cart/<variantId>:<quantity>?discount=<CODE>&attributes[host]=<HOST>
 * Shopify builds a cart with that line, applies the rep's discount code (Ship to me only), sets the
 * "host" cart attribute (which the order webhook reads from note_attributes) and
 * goes straight to checkout.
 */
export function cartPermalink(
  config: StoreConfig,
  delivery: Delivery,
  quantity: number,
  hostCode: string | null,
  discountCode: string | null = null,
): string {
  const variant = config.variants[delivery];
  if (!variant) throw new Error(`No variant configured for ${delivery}`);
  const url = new URL(`https://${config.domain}/cart/${variant}:${quantity}`);
  if (discountCode && delivery === "alone") url.searchParams.set("discount", discountCode);
  if (hostCode) url.searchParams.set(`attributes[${HOST_ATTRIBUTE}]`, hostCode);
  return url.toString();
}

/** Where the storefront publishes the product's public JSON (variants with "available"). */
export function productJsonUrl(config: StoreConfig): string | null {
  return config.productHandle ? `https://${config.domain}/products/${config.productHandle}.js` : null;
}

/**
 * Sold out = Shopify says the Ship to me variant isn't available (inventory 0
 * with "continue selling when out of stock" off). Anything unreadable, or the
 * variant missing from the JSON, counts as not sold out: checkout itself still
 * refuses out-of-stock carts, and a broken check shouldn't hide the button.
 */
export function isSoldOut(productJson: unknown, variantId: string): boolean {
  const variants = (productJson as { variants?: { id?: unknown; available?: unknown }[] } | null)?.variants;
  if (!Array.isArray(variants)) return false;
  const v = variants.find((x) => String(x?.id) === variantId);
  return v?.available === false;
}

/** Whole dollars when it's a round amount: 1500 → "$15", 1899 → "$18.99". */
export function priceText(cents: number): string {
  return cents % 100 === 0 ? `$${cents / 100}` : `$${(cents / 100).toFixed(2)}`;
}

/**
 * Price lines for the buy flow. Only rendered once the store is open; nothing
 * priced shows while STORE_OPEN is off. The box line only shows while boxes are live.
 */
export function priceLines(): Record<Delivery, string> {
  const saving = UNIT_PRICE_CENTS.alone - UNIT_PRICE_CENTS.box;
  return {
    box: `${priceText(UNIT_PRICE_CENTS.box)} · save ${priceText(saving)}`,
    alone: `${priceText(UNIT_PRICE_CENTS.alone)} · free shipping`,
  };
}

/** The buy page, carrying the host link along: "/buy" or "/buy?host=LINCOLN-7KX". */
export function buyHref(hostCode: string | null): string {
  return hostCode ? `/buy?host=${encodeURIComponent(hostCode)}` : "/buy";
}
