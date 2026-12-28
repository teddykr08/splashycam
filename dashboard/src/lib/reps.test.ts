import { beforeEach, describe, expect, it } from "vitest";
import { syncShopifyDiscount } from "./host-codes";
import { recordOrder } from "./orders";
import { loadOpenBoxes } from "./school-box";
import {
  buildRepRows,
  createRep,
  deleteRep,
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
    expect(parseRepCode("splashrep")).toBeNull(); // the site's own shared code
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
  const list = (19.99 * quantity).toFixed(2);
  const off = opts.codes?.length ? 2.5 * quantity : 0;
  return {
    id,
    email: "buyer@example.test",
    total_line_items_price: list,
    current_subtotal_price: (19.99 * quantity - off).toFixed(2),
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

  it("cancelled orders don't count; box units earn $5", () => {
    const rows = buildRepRows(
      [{ ...ONT } as unknown as RepHost],
      [
        { host_id: "h1", units: 2, shipping: "alone", status: "charged", attributed_by: "link" },
        { host_id: "h1", units: 5, shipping: "box", status: "cancelled", attributed_by: "code" },
        { host_id: "h1", units: 3, shipping: "box", status: "charged", attributed_by: "link" },
      ],
      [],
    );
    expect(rows[0]).toMatchObject({ units: 5, viaLink: 2, viaCodeOnly: 0, owedCents: 500 + 1500 });
  });
});

describe("a school box order", () => {
  it("joins the rep's box, earns $5, needs no address, and shows in /admin", async () => {
    const tables: Record<string, Row[]> = {
      hosts: [{ ...ONT, boxes_enabled: true, school: "Malibu High", game_starts_at: "2027-01-18T20:00:00.000Z" }],
      orders: [],
      boxes: [],
      payouts: [],
    };
    const db = fakeDb(tables, {}, { defaults: { boxes: () => ({ status: "open", opened_at: "2026-12-28T20:00:00Z", filled_at: null }) } });
    const boxOrder: ShopifyOrder = {
      id: 77,
      email: "sam@example.test",
      total_line_items_price: "29.98",
      current_subtotal_price: "29.98",
      note_attributes: [{ name: "host", value: "ONT-7KX" }],
      customer: { first_name: "Sam", last_name: "Buyer" },
      line_items: [{ variant_title: "School box", quantity: 2 }],
    };
    expect(await recordOrder(db, parseOrder(boxOrder)!)).toMatchObject({ result: "recorded", shipping: "box", flag: null });
    expect(tables.orders[0]).toMatchObject({ units: 2, host_cut_cents: 1000, ship_to: null, buyer_name: "Sam Buyer" });
    expect((await loadRepRows(db))[0]).toMatchObject({ units: 2, owedCents: 1000 });
    expect(await loadOpenBoxes(db)).toMatchObject([
      { school: "Malibu High", units: 2, cutCents: 1000, closesAt: "2027-01-11T20:00:00.000Z", full: false, orders: [{ buyer_name: "Sam Buyer", units: 2 }] },
    ]);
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

describe("new reps (/admin and the /hosts self-serve signup)", () => {
  let n = 0;
  const db = (tables: Record<string, Row[]>) =>
    fakeDb(tables, {}, {
      unique: { hosts: ["discount_code", "slug", "code"] },
      defaults: { hosts: () => ({ dashboard_token: `tok${++n}`, link_visits: 0, slug_custom: false }) },
    });

  it("code only: capitals, the slug is the code in lowercase, and they get a dashboard token", async () => {
    const tables: Record<string, Row[]> = { hosts: [] };
    const r = await createRep(db(tables), " west_hs27 ", "someone");
    expect(r).toMatchObject({ ok: true, code: "WEST_HS27", slug: "west-hs27" });
    expect(r.ok && r.token).toMatch(/^tok/);
    expect(tables.hosts[0]).toMatchObject({ discount_code: "WEST_HS27", slug: "west-hs27", instagram: "someone", boxes_enabled: false });
  });

  it("a code someone already has, or the same code in other letters, is taken", async () => {
    const tables: Record<string, Row[]> = { hosts: [] };
    expect((await createRep(db(tables), "ONTARIO", null)).ok).toBe(true);
    expect(await createRep(db(tables), "ontario", null)).toEqual({ ok: false, message: "ONTARIO is taken. Pick another code." });
    expect(tables.hosts).toHaveLength(1);
  });

  it("a code whose link would be a page on the site is refused; so is junk", async () => {
    const tables: Record<string, Row[]> = { hosts: [] };
    for (const code of ["BUY", "admin", "Hosts", "story"]) expect((await createRep(db(tables), code, null)).ok).toBe(false);
    for (const code of ["", "x", "has space", "emoji🙂", "a".repeat(31)]) expect((await createRep(db(tables), code, null)).ok).toBe(false);
    expect(tables.hosts).toHaveLength(0);
  });
});

describe("deleting a rep", () => {
  it("a rep with no sales is deleted", async () => {
    const tables: Record<string, Row[]> = { hosts: [{ id: "h1" }, { id: "h2" }], orders: [], boxes: [], payouts: [] };
    expect(await deleteRep(fakeDb(tables), "h1")).toEqual({ ok: true });
    expect(tables.hosts).toEqual([{ id: "h2" }]);
  });

  it("a rep with orders or payouts stays", async () => {
    const tables: Record<string, Row[]> = {
      hosts: [{ id: "h1" }, { id: "h2" }],
      orders: [{ id: "o1", host_id: "h1" }],
      boxes: [],
      payouts: [{ id: "p1", host_id: "h2" }],
    };
    for (const id of ["h1", "h2"]) expect((await deleteRep(fakeDb(tables), id)).ok).toBe(false);
    expect(tables.hosts).toHaveLength(2);
  });
});
