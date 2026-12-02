import { beforeEach, describe, expect, it } from "vitest";
import { syncShopifyDiscount } from "./host-codes";
import { recordOrder } from "./orders";
import {
  buildRepRows,
  isCustomSlug,
  isPreviewBot,
  loadRepRows,
  parseRepCode,
  parseSlug,
  recordPayout,
  slugAfterCodeChange,
  slugForCode,
  visitRedirect,
  type RepHost,
} from "./reps";
import { parseOrder, type ShopifyOrder } from "./shopify";
import { fakeDb, type Row } from "./testing/fake-db";

const IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";

describe("slugs and codes", () => {
  it("slugs are lowercase, 2-40 chars, and can't be a page", () => {
    expect(parseSlug(" Ontario ")).toBe("ontario");
    expect(parseSlug("/west-hs-27")).toBe("west-hs-27");
    expect(parseSlug("buy")).toBeNull();
    expect(parseSlug("admin")).toBeNull();
    expect(parseSlug("a")).toBeNull();
    expect(parseSlug("on tario")).toBeNull();
  });
  it("codes are uppercased", () => {
    expect(parseRepCode(" ontario ")).toBe("ONTARIO");
    expect(parseRepCode("bad code")).toBeNull();
  });
  it("the slug is the code in lowercase", () => {
    expect(slugForCode("ONTARIO")).toBe("ontario");
    expect(slugForCode("WV_27")).toBe("wv-27");
    expect(slugForCode("BUY")).toBeNull(); // a page on the site
  });
  it("changing a code moves the slug, unless it was edited by hand", () => {
    expect(slugAfterCodeChange({ slug_custom: false }, "ONTARIO2")).toBe("ontario2");
    expect(slugAfterCodeChange({ slug_custom: true }, "ONTARIO2")).toBeNull();
    expect(slugAfterCodeChange({ slug_custom: false }, "ADMIN")).toBeNull();
  });
  it("a hand-typed slug is custom unless it matches the code", () => {
    expect(isCustomSlug("ONTARIO", "ont-high")).toBe(true);
    expect(isCustomSlug("ONTARIO", "ontario")).toBe(false);
    expect(isCustomSlug(null, "ontario")).toBe(true);
  });
  it("link-preview bots and crawlers aren't people", () => {
    expect(isPreviewBot(IPHONE)).toBe(false);
    expect(isPreviewBot("facebookexternalhit/1.1")).toBe(true);
    expect(isPreviewBot("Mozilla/5.0 (compatible; Googlebot/2.1)")).toBe(true);
    expect(isPreviewBot(null)).toBe(true);
  });
});

// count_link_visit as the SQL function does it: +1 and return the host code.
const countVisit = (args: Record<string, unknown>, tables: Record<string, Row[]>) => {
  const h = tables.hosts.find((r) => r.slug === args.p_slug);
  if (!h) return null;
  h.link_visits = (h.link_visits as number) + 1;
  return h.code;
};

const ONT = { id: "h1", name: null, school: null, code: "ONT-7KX", slug: "ontario", slug_custom: false, instagram: "ava.ont", discount_code: "ONTARIO", shopify_discount_id: null, link_visits: 0, boxes_enabled: false };
const WV = { id: "h2", name: null, school: null, code: "WV-2AB", slug: "westvalley", slug_custom: true, instagram: null, discount_code: "WV27", shopify_discount_id: null, link_visits: 0, boxes_enabled: false };

describe("/<slug> visits", () => {
  let tables: Record<string, Row[]>;
  beforeEach(() => {
    tables = { hosts: [{ ...ONT }, { ...WV }] };
  });
  const visit = (slug: string, ua: string | null = IPHONE) => visitRedirect(fakeDb(tables, { count_link_visit: countVisit }), slug, ua);

  it("/ontario → the buy page with Ava attached, and the visit counts", async () => {
    expect(await visit("ontario")).toBe("/buy?host=ONT-7KX");
    expect(await visit("Ontario")).toBe("/buy?host=ONT-7KX");
    expect(tables.hosts[0].link_visits).toBe(2);
    expect(tables.hosts[1].link_visits).toBe(0);
  });
  it("a link preview still lands right but doesn't count", async () => {
    expect(await visit("ontario", "facebookexternalhit/1.1")).toBe("/buy?host=ONT-7KX");
    expect(tables.hosts[0].link_visits).toBe(0);
  });
  it("unknown or invalid slug → home", async () => {
    expect(await visit("nobody")).toBe("/");
    expect(await visit("wp-login.php")).toBe("/");
  });
});

// ---------------------------------------------------------------- orders → table → payouts
const order = (id: number, opts: { link?: string; codes?: string[]; quantity?: number }): ShopifyOrder => {
  const quantity = opts.quantity ?? 1;
  const list = (18.99 * quantity).toFixed(2);
  const off = opts.codes?.length ? 2 * quantity : 0;
  return {
    id,
    email: "buyer@example.test",
    total_line_items_price: list,
    current_subtotal_price: (18.99 * quantity - off).toFixed(2),
    note_attributes: opts.link ? [{ name: "host", value: opts.link }] : [],
    discount_codes: (opts.codes ?? []).map((code) => ({ code })),
    shipping_address: { name: "Sam Buyer", address1: "1 Main", city: "Town", province_code: "CA", zip: "90001" },
    line_items: [{ variant_title: "Ship to me", quantity }],
  };
};

describe("rep table: attribution 3 ways, owed, mark paid", () => {
  let tables: Record<string, Row[]>;
  beforeEach(() => {
    tables = { hosts: [{ ...ONT, link_visits: 7 }, { ...WV }], orders: [], payouts: [] };
  });
  const db = () => fakeDb(tables);
  const record = (o: ShopifyOrder) => recordOrder(db(), parseOrder(o)!);

  it("link only, code only, both: each one sale for Ava, never twice", async () => {
    await record(order(1, { link: "ONT-7KX", quantity: 2 })); // link
    await record(order(2, { codes: ["ontario"] })); // code only (typed lowercase)
    await record(order(3, { link: "ONT-7KX", codes: ["ONTARIO"], quantity: 3 })); // both
    await record(order(3, { link: "ONT-7KX", codes: ["ONTARIO"], quantity: 3 })); // webhook retry
    await record(order(4, {})); // nobody's

    expect(tables.orders.map((o) => [o.host_id, o.attributed_by])).toEqual([
      ["h1", "link"],
      ["h1", "code"],
      ["h1", "both"],
      [null, null],
    ]);
    const [ava, ben] = await loadRepRows(db());
    expect(ava).toMatchObject({ link_visits: 7, viaLink: 2, viaCodeOnly: 1, units: 6, owedCents: 1500, paidCents: 0, dueCents: 1500 });
    expect(ben).toMatchObject({ viaLink: 0, viaCodeOnly: 0, units: 0, owedCents: 0, dueCents: 0 });
  });

  it("mark paid records what's owed; again later pays only the new units", async () => {
    await record(order(1, { link: "ONT-7KX", quantity: 2 }));
    const monday = new Date("2027-01-04T20:00:00Z");
    expect(await recordPayout(db(), "h1", monday)).toEqual({ paidCents: 500 });
    expect(await recordPayout(db(), "h1", monday)).toEqual({ paidCents: 0 }); // nothing due: no row
    expect(tables.payouts).toHaveLength(1);

    await record(order(2, { codes: ["ONTARIO"] }));
    await recordPayout(db(), "h1", new Date("2027-01-06T20:00:00Z")); // same week: adds to that row
    expect(tables.payouts).toMatchObject([{ host_id: "h1", week_start: "2027-01-04", amount_cents: 750 }]);
    await record(order(5, { link: "ONT-7KX" }));
    await recordPayout(db(), "h1", new Date("2027-01-12T20:00:00Z")); // next week: new row
    expect(tables.payouts.map((p) => p.amount_cents)).toEqual([750, 250]);

    const [ava] = await loadRepRows(db());
    expect(ava).toMatchObject({ units: 4, owedCents: 1000, paidCents: 1000, dueCents: 0 });
  });

  it("cancelled orders don't count", () => {
    const rows = buildRepRows(
      [{ ...ONT } as RepHost],
      [
        { host_id: "h1", units: 2, status: "charged", attributed_by: "link" },
        { host_id: "h1", units: 5, status: "cancelled", attributed_by: "code" },
      ],
      [],
    );
    expect(rows[0]).toMatchObject({ units: 2, viaLink: 1, viaCodeOnly: 0, owedCents: 500 });
  });
});

describe("rep code in Shopify (HOST_CODES on)", () => {
  const ENV = { SHOPIFY_STORE_DOMAIN: "new-store.myshopify.com", SHOPIFY_ADMIN_ACCESS_TOKEN: "shpat_test", SHOPIFY_VARIANT_SHIP_TO_ME: "222" };
  const fetchFrom = (responses: unknown[]) =>
    (async () => new Response(JSON.stringify(responses.shift()), { status: 200 })) as unknown as typeof fetch;

  it("creates the $2 discount for the admin's code and saves its id", async () => {
    const tables: Record<string, Row[]> = { hosts: [{ ...ONT }] };
    const f = fetchFrom([{ data: { discountCodeBasicCreate: { codeDiscountNode: { id: "gid://1" }, userErrors: [] } } }]);
    expect(await syncShopifyDiscount(fakeDb(tables), "h1", ENV, f)).toEqual({ ok: true });
    expect(tables.hosts[0].shopify_discount_id).toBe("gid://1");
  });

  it("a code already made in Shopify by hand is adopted", async () => {
    const tables: Record<string, Row[]> = { hosts: [{ ...ONT }] };
    const f = fetchFrom([
      { data: { discountCodeBasicCreate: { codeDiscountNode: null, userErrors: [{ field: ["code"], message: "taken", code: "TAKEN" }] } } },
      { data: { codeDiscountNodeByCode: { id: "gid://existing" } } },
    ]);
    expect(await syncShopifyDiscount(fakeDb(tables), "h1", ENV, f)).toEqual({ ok: true });
    expect(tables.hosts[0].shopify_discount_id).toBe("gid://existing");
  });

  it("no Admin API token: never calls Shopify, saving just keeps the code text", async () => {
    const tables: Record<string, Row[]> = { hosts: [{ ...ONT }] };
    let called = false;
    const f = (async () => {
      called = true;
      return new Response("{}");
    }) as unknown as typeof fetch;
    const r = await syncShopifyDiscount(fakeDb(tables), "h1", { SHOPIFY_STORE_DOMAIN: "new-store.myshopify.com", SHOPIFY_VARIANT_SHIP_TO_ME: "222" }, f);
    expect(r).toEqual({ ok: true, skipped: true });
    expect(called).toBe(false);
    expect(tables.hosts[0]).toMatchObject({ discount_code: "ONTARIO", shopify_discount_id: null });
  });
});
