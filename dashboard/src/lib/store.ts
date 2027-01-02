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
 *   HIDE_BOXES=true                   hides every School box (flags.ts)
 */
import { DEPOP_PRICE_CENTS, UNIT_PRICE_CENTS, type Delivery } from "./rules";
import { FOR_ATTRIBUTE, HOST_ATTRIBUTE, PAGE_ATTRIBUTE } from "./variants";

export const MAX_QUANTITY = 10;
/** Scarcity line in the buy flow. No unit count: the drop size can change. */
export const FIRST_DROP_NOTE = "first drop is limited";
export const DEFAULT_STORE_DOMAIN = "nki1un-ai.myshopify.com";

/**
 * The $14.99 "School box" variant. Its own unlisted Shopify product (no shipping
 * address asked), so rep codes and SCOPE10 can't stack on the box price.
 */
export const BOX_VARIANT = "69938553684197";

export interface HostForLink {
  code: string;
  school: string | null;
  boxes_enabled: boolean;
  ship_to: unknown;
}

/** School box only when the rep's box takes orders (school-box.loadBoxProgress). Everyone else gets Ship to me. */
export function deliveryOptions(boxOpen: boolean, boxesLive: boolean): Delivery[] {
  return boxesLive && boxOpen ? ["box", "alone"] : ["alone"];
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
  if (!isId(alone)) {
    console.error("[store] STORE_OPEN is on but SHOPIFY_VARIANT_SHIP_TO_ME isn't a numeric variant id");
    return null;
  }
  const domain = env.SHOPIFY_STORE_DOMAIN?.trim() || DEFAULT_STORE_DOMAIN;
  const handle = env.SHOPIFY_PRODUCT_HANDLE?.trim() ?? "";
  return {
    domain,
    variants: boxesLive ? { alone, box: BOX_VARIANT } : { alone },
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
  forName: string | null = null,
  buyerKey: string | null = null,
): string {
  const variant = config.variants[delivery];
  if (!variant) throw new Error(`No variant configured for ${delivery}`);
  const url = new URL(`https://${config.domain}/cart/${variant}:${quantity}`);
  if (discountCode && delivery === "alone") url.searchParams.set("discount", discountCode);
  if (hostCode) url.searchParams.set(`attributes[${HOST_ATTRIBUTE}]`, hostCode);
  if (forName && delivery === "box") url.searchParams.set(`attributes[${FOR_ATTRIBUTE}]`, forName);
  if (buyerKey) url.searchParams.set(`attributes[${PAGE_ATTRIBUTE}]`, buyerKey);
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

/** "$14.99 · free shipping", next to the Buy now buttons on "/". */
export const PRICE_LINE = `${priceText(UNIT_PRICE_CENTS.alone)} · free shipping`;

/** The same spot while the Depop listing is up: the lowest price first. */
export const DEPOP_PRICE_LINE = `from ${priceText(DEPOP_PRICE_CENTS)}`;

/** The buy page, carrying the host link along: "/buy" or "/buy?host=LINCOLN-7KX". */
export function buyHref(hostCode: string | null): string {
  return hostCode ? `/buy?host=${encodeURIComponent(hostCode)}` : "/buy";
}
