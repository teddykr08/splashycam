/**
 * Server-only: is the Ship to me variant sold out on Shopify? Reads the
 * storefront's public product JSON (/products/<handle>.js), no API token needed.
 * Fails open (not sold out) when it can't tell: no handle set, the store's
 * password page is up, Shopify is slow, etc. See store.isSoldOut.
 */
import { isSoldOut, productJsonUrl, type StoreConfig } from "./store";

export async function checkSoldOut(config: StoreConfig): Promise<boolean> {
  const url = productJsonUrl(config);
  if (!url) return false;
  try {
    const res = await fetch(url, {
      cache: "no-store",
      headers: { accept: "application/json" },
      signal: AbortSignal.timeout(3000),
    });
    if (!res.ok) {
      console.error(`[inventory] ${url} answered ${res.status}`);
      return false;
    }
    return isSoldOut(await res.json(), config.variants.alone);
  } catch (error) {
    console.error("[inventory] could not read", url, error);
    return false;
  }
}
