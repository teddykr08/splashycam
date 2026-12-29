/**
 * A buyer's private order page: https://www.splashycam.shop/o/<key>
 * We make a random key at checkout and it rides on the order as the cart
 * attribute "page", so Shopify's emails can link to it:
 *   https://www.splashycam.shop/o/{{ attributes.page }}
 */
import { randomBytes } from "node:crypto";

export const newBuyerKey = () => randomBytes(16).toString("hex");

/** The key if it looks like one of ours, else null. */
export function parseBuyerKey(raw: unknown): string | null {
  const key = String(raw ?? "").trim();
  return /^[0-9a-f]{32}$/.test(key) ? key : null;
}
