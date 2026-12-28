import { describe, expect, it } from "vitest";
import { boxesLive } from "./flags";
import {
  buyHref,
  cartPermalink,
  DEFAULT_BOX_VARIANT,
  FIRST_DROP_NOTE,
  deliveryOptions,
  isSoldOut,
  parseQuantity,
  priceLines,
  priceText,
  productJsonUrl,
  readStoreConfig,
} from "./store";
import { parseHostCode } from "./variants";

const ENV = { STORE_OPEN: "true", SHOPIFY_VARIANT_SHIP_TO_ME: "222", SHOPIFY_PRODUCT_HANDLE: "splashy-cam" };

describe("boxes flag", () => {
  it("on unless BOXES_LIVE is false", () => {
    expect(boxesLive({})).toBe(true);
    expect(boxesLive({ BOXES_LIVE: " False " })).toBe(false);
    expect(boxesLive({ BOXES_LIVE: " TRUE " })).toBe(true);
  });
});

const NOW = new Date("2026-12-28T20:00:00Z");
const GAME = "2027-01-18T20:00:00.000Z";
const on = { boxes_enabled: true, game_starts_at: GAME };
const off = { boxes_enabled: false, game_starts_at: GAME };

describe("store", () => {
  it("boxes off: Ship to me only, whatever the host's boxes setting", () => {
    expect(deliveryOptions(null, false)).toEqual(["alone"]);
    expect(deliveryOptions(on, false, NOW)).toEqual(["alone"]);
    expect(deliveryOptions(off, false, NOW)).toEqual(["alone"]);
  });

  it("boxes live: School box only through a host link whose boxes are on", () => {
    expect(deliveryOptions(null, true)).toEqual(["alone"]);
    expect(deliveryOptions(on, true, NOW)).toEqual(["box", "alone"]);
    expect(deliveryOptions(off, true, NOW)).toEqual(["alone"]);
    // no game date, or 7 days before it has come: closed
    expect(deliveryOptions({ boxes_enabled: true, game_starts_at: null }, true, NOW)).toEqual(["alone"]);
    expect(deliveryOptions(on, true, new Date("2027-01-11T19:59:00Z"))).toEqual(["box", "alone"]);
    expect(deliveryOptions(on, true, new Date("2027-01-11T20:00:00Z"))).toEqual(["alone"]);
  });

  it("boxes off: only the Ship to me variant is needed or used", () => {
    expect(readStoreConfig({}, false)).toBeNull();
    expect(readStoreConfig({ ...ENV, STORE_OPEN: "false" }, false)).toBeNull();
    expect(readStoreConfig({ ...ENV, STORE_OPEN: "1" }, false)).toBeNull();
    expect(readStoreConfig({ ...ENV, SHOPIFY_VARIANT_SHIP_TO_ME: "" }, false)).toBeNull();
    expect(readStoreConfig({ ...ENV, SHOPIFY_VARIANT_SHIP_TO_ME: "gid://shopify/ProductVariant/1" }, false)).toBeNull();
    expect(readStoreConfig({ ...ENV, SHOPIFY_VARIANT_SCHOOL_BOX: "111" }, false)).toEqual({
      domain: "nki1un-ai.myshopify.com",
      variants: { alone: "222" },
      productHandle: "splashy-cam",
    });
  });

  it("boxes live: the School box variant has a default, and never takes a discount code", () => {
    const config = readStoreConfig(ENV, true)!;
    expect(config.variants).toEqual({ alone: "222", box: DEFAULT_BOX_VARIANT });
    const url = new URL(cartPermalink(config, "box", 2, "ONT-7KX", "ONTARIO"));
    expect(url.pathname).toBe(`/cart/${DEFAULT_BOX_VARIANT}:2`);
    expect(url.searchParams.has("discount")).toBe(false);
    expect(url.searchParams.get("attributes[host]")).toBe("ONT-7KX");
    expect(readStoreConfig({ ...ENV, SHOPIFY_VARIANT_SCHOOL_BOX: "111" }, true)?.variants).toEqual({ alone: "222", box: "111" });
  });

  it("cart permalink: Ship to me variant, quantity, host attribute", () => {
    const config = readStoreConfig(ENV, false)!;
    const url = new URL(cartPermalink(config, "alone", 3, "LINCOLN-7KX"));
    expect(url.origin + url.pathname).toBe("https://nki1un-ai.myshopify.com/cart/222:3");
    expect(url.searchParams.get("attributes[host]")).toBe("LINCOLN-7KX");
    expect(cartPermalink(config, "alone", 1, null)).toBe("https://nki1un-ai.myshopify.com/cart/222:1");
    expect(() => cartPermalink(config, "box", 1, null)).toThrow();
  });

  it("sold out only when Shopify says the Ship to me variant isn't available", () => {
    const json = (available: unknown) => ({ variants: [{ id: 111, available: true }, { id: 222, available }] });
    expect(isSoldOut(json(false), "222")).toBe(true);
    expect(isSoldOut(json(true), "222")).toBe(false);
    expect(isSoldOut(json(undefined), "222")).toBe(false);
    expect(isSoldOut({ variants: [{ id: 111, available: false }] }, "222")).toBe(false);
    expect(isSoldOut("<html>password</html>", "222")).toBe(false);
    expect(isSoldOut(null, "222")).toBe(false);
  });

  it("product JSON url needs a handle", () => {
    expect(productJsonUrl(readStoreConfig(ENV, false)!)).toBe("https://nki1un-ai.myshopify.com/products/splashy-cam.js");
    expect(productJsonUrl(readStoreConfig({ ...ENV, SHOPIFY_PRODUCT_HANDLE: "" }, false)!)).toBeNull();
    expect(productJsonUrl(readStoreConfig({ ...ENV, SHOPIFY_PRODUCT_HANDLE: "../admin" }, false)!)).toBeNull();
  });

  it("quantity is a whole number from 1 to 10", () => {
    expect(parseQuantity("1")).toBe(1);
    expect(parseQuantity(" 10 ")).toBe(10);
    for (const bad of ["0", "11", "2.5", "-1", "", "abc", null]) expect(parseQuantity(bad)).toBeNull();
  });

  it("host codes from the URL are tidied or rejected", () => {
    expect(parseHostCode(" lincoln-7kx ")).toBe("LINCOLN-7KX");
    expect(parseHostCode("a")).toBeNull();
    expect(parseHostCode("bad code!")).toBeNull();
    expect(parseHostCode(["LINCOLN-7KX"])).toBeNull();
    expect(parseHostCode(undefined)).toBeNull();
  });

  it("prices: Ship to me $19.99 with free shipping", () => {
    expect(priceLines().alone).toBe("$19.99 · free shipping");
    expect(priceLines().box).toBe("$14.99 · normally $19.99");
    expect(priceText(1500)).toBe("$15");
  });

  it("Buy now keeps the host link; the drop note has no unit count", () => {
    expect(buyHref(null)).toBe("/buy");
    expect(buyHref("LINCOLN-7KX")).toBe("/buy?host=LINCOLN-7KX");
    expect(FIRST_DROP_NOTE).toBe("first drop is limited");
    expect(FIRST_DROP_NOTE).not.toMatch(/\d/);
  });

  it("rep checkout: their discount code and the host attribute ride on the cart link", () => {
    const config = readStoreConfig(ENV, false)!;
    const url = new URL(cartPermalink(config, "alone", 2, "ONT-7KX", "ONTARIO"));
    expect(url.pathname).toBe("/cart/222:2");
    expect(url.searchParams.get("discount")).toBe("ONTARIO");
    expect(url.searchParams.get("attributes[host]")).toBe("ONT-7KX");
    expect(new URL(cartPermalink(config, "alone", 1, "ONT-7KX")).searchParams.has("discount")).toBe(false);
  });
});
