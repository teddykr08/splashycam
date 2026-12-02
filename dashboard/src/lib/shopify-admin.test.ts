import { beforeEach, describe, expect, it } from "vitest";
import { accessToken, clearTokenCache, createHostDiscount, DEFAULT_API_VERSION, findDiscountIdByCode, readAdminConfig } from "./shopify-admin";

const ENV = { SHOPIFY_STORE_DOMAIN: "new-store.myshopify.com", SHOPIFY_ADMIN_ACCESS_TOKEN: "shpat_test" };

/** Records requests and answers from a queue. */
function fakeFetch(responses: unknown[]) {
  const calls: { url: string; init: RequestInit }[] = [];
  const impl = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    return new Response(JSON.stringify(responses.shift()), { status: 200, headers: { "content-type": "application/json" } });
  }) as unknown as typeof fetch;
  return { impl, calls };
}

const created = { data: { discountCodeBasicCreate: { codeDiscountNode: { id: "gid://shopify/DiscountCodeNode/9" }, userErrors: [] } } };

describe("Shopify Admin config", () => {
  it("store domain comes from env and must be *.myshopify.com (no default store)", () => {
    expect(readAdminConfig({}).ok).toBe(false);
    expect(readAdminConfig({ ...ENV, SHOPIFY_STORE_DOMAIN: "www.splashycam.shop" }).ok).toBe(false);
    const r = readAdminConfig(ENV);
    expect(r.ok && r.config).toMatchObject({ domain: "new-store.myshopify.com", apiVersion: DEFAULT_API_VERSION });
  });

  it("needs a token or client id + secret", () => {
    expect(readAdminConfig({ SHOPIFY_STORE_DOMAIN: "a.myshopify.com" }).ok).toBe(false);
    expect(readAdminConfig({ SHOPIFY_STORE_DOMAIN: "a.myshopify.com", SHOPIFY_CLIENT_ID: "id" }).ok).toBe(false);
    expect(readAdminConfig({ SHOPIFY_STORE_DOMAIN: "a.myshopify.com", SHOPIFY_CLIENT_ID: "id", SHOPIFY_CLIENT_SECRET: "s" }).ok).toBe(true);
  });
});

describe("creating a host discount", () => {
  beforeEach(clearTokenCache);

  it("sends $2 off each Ship to me unit only, to the env's store", async () => {
    const r = readAdminConfig(ENV);
    if (!r.ok) throw new Error(r.reason);
    const { impl, calls } = fakeFetch([created]);
    const result = await createHostDiscount(
      r.config,
      { code: "MVHASSASSIN2027", hostName: "Ethan", hostCode: "MVH-7KX", variantId: "222", startsAt: new Date("2027-01-01T00:00:00Z") },
      impl,
    );
    expect(result).toEqual({ ok: true, id: "gid://shopify/DiscountCodeNode/9" });
    expect(calls[0].url).toBe(`https://new-store.myshopify.com/admin/api/${DEFAULT_API_VERSION}/graphql.json`);
    expect((calls[0].init.headers as Record<string, string>)["x-shopify-access-token"]).toBe("shpat_test");
    const body = JSON.parse(String(calls[0].init.body));
    expect(body.query).toContain("discountCodeBasicCreate(basicCodeDiscount: $input)");
    expect(body.variables.input).toEqual({
      title: "Host Ethan (MVH-7KX)",
      code: "MVHASSASSIN2027",
      startsAt: "2027-01-01T00:00:00.000Z",
      context: { all: "ALL" },
      customerGets: {
        value: { discountAmount: { amount: "2.00", appliesOnEachItem: true } },
        items: { products: { productVariantsToAdd: ["gid://shopify/ProductVariant/222"] } },
      },
      combinesWith: { orderDiscounts: false, productDiscounts: false, shippingDiscounts: false },
    });
  });

  it("a taken code is reported as taken", async () => {
    const r = readAdminConfig(ENV);
    if (!r.ok) throw new Error(r.reason);
    const { impl } = fakeFetch([
      { data: { discountCodeBasicCreate: { codeDiscountNode: null, userErrors: [{ field: ["code"], message: "Code must be unique.", code: "TAKEN" }] } } },
    ]);
    const result = await createHostDiscount(r.config, { code: "X1", hostName: "a", hostCode: "b", variantId: "1", startsAt: new Date() }, impl);
    expect(result).toEqual({ ok: false, taken: true, message: "Code must be unique." });
  });

  it("client credentials: fetches a token once, then reuses it", async () => {
    const r = readAdminConfig({ SHOPIFY_STORE_DOMAIN: "new-store.myshopify.com", SHOPIFY_CLIENT_ID: "cid", SHOPIFY_CLIENT_SECRET: "csecret" });
    if (!r.ok) throw new Error(r.reason);
    const { impl, calls } = fakeFetch([{ access_token: "tok1", expires_in: 86399 }]);
    expect(await accessToken(r.config, impl, 0)).toBe("tok1");
    expect(await accessToken(r.config, impl, 1000)).toBe("tok1");
    expect(calls).toHaveLength(1);
    expect(calls[0].url).toBe("https://new-store.myshopify.com/admin/oauth/access_token");
    expect(String(calls[0].init.body)).toBe("grant_type=client_credentials&client_id=cid&client_secret=csecret");
  });

  it("finds the discount that already uses a code", async () => {
    const r = readAdminConfig(ENV);
    if (!r.ok) throw new Error(r.reason);
    const { impl, calls } = fakeFetch([
      { data: { codeDiscountNodeByCode: { id: "gid://shopify/DiscountCodeNode/5" } } },
      { data: { codeDiscountNodeByCode: null } },
    ]);
    expect(await findDiscountIdByCode(r.config, "ONTARIO", impl)).toBe("gid://shopify/DiscountCodeNode/5");
    expect(JSON.parse(String(calls[0].init.body)).variables).toEqual({ code: "ONTARIO" });
    expect(await findDiscountIdByCode(r.config, "NOPE", impl)).toBeNull();
  });
});
