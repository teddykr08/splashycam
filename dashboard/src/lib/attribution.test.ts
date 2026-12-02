import { beforeEach, describe, expect, it } from "vitest";
import { attributeOrder, discountCodeFor, normalizeDiscountCodes } from "./attribution";
import { recordOrder } from "./orders";
import { parseOrder, type ShopifyOrder } from "./shopify";
import type { Db } from "./supabase/admin";

describe("attributeOrder", () => {
  it("link only → that host, via link", () => {
    expect(attributeOrder("h1", null)).toEqual({ hostId: "h1", by: "link", flag: null });
  });
  it("code only → that host, via code", () => {
    expect(attributeOrder(null, "h1")).toEqual({ hostId: "h1", by: "code", flag: null });
  });
  it("both, same host → one sale, via both", () => {
    expect(attributeOrder("h1", "h1")).toEqual({ hostId: "h1", by: "both", flag: null });
  });
  it("both, different hosts → the link wins, flagged", () => {
    expect(attributeOrder("h1", "h2")).toEqual({ hostId: "h1", by: "link", flag: "host_conflict" });
  });
  it("neither → no host", () => {
    expect(attributeOrder(null, null)).toEqual({ hostId: null, by: null, flag: null });
  });
});

describe("discount codes", () => {
  it("host code = Instagram handle in caps, no dots; host code when there's no handle", () => {
    expect(discountCodeFor({ instagram: "mvh.assassin.2027", code: "MVH-7KX" })).toBe("MVHASSASSIN2027");
    expect(discountCodeFor({ instagram: "wv27_seniors", code: "WV-7KX" })).toBe("WV27_SENIORS");
    expect(discountCodeFor({ instagram: null, code: "LINCOLN-7KX" })).toBe("LINCOLN-7KX");
    expect(discountCodeFor({ instagram: "mvh.assassin.2027", code: "X" }, "42")).toBe("MVHASSASSIN202742");
    expect(discountCodeFor({ instagram: "a".repeat(30), code: "X" }, "42")).toHaveLength(30);
  });
  it("codes typed at checkout are uppercased and de-duplicated", () => {
    expect(normalizeDiscountCodes([" mvhassassin2027 ", "MVHASSASSIN2027", "", null, "bad code!"])).toEqual(["MVHASSASSIN2027"]);
  });
});

// ---------------------------------------------------------------- webhook path
// recordOrder against a tiny in-memory stand-in for the Supabase client: just the
// query shapes recordOrder uses (eq / in / is, maybeSingle / single, insert).
type Row = Record<string, unknown>;
function fakeDb(tables: Record<string, Row[]>): Db {
  class Query implements PromiseLike<{ data: unknown; error: null }> {
    private filters: ((r: Row) => boolean)[] = [];
    private toInsert: Row | null = null;
    constructor(private table: string) {}
    select() {
      return this;
    }
    eq(col: string, v: unknown) {
      this.filters.push((r) => r[col] === v);
      return this;
    }
    in(col: string, vs: unknown[]) {
      this.filters.push((r) => vs.includes(r[col]));
      return this;
    }
    is(col: string, v: unknown) {
      this.filters.push((r) => (r[col] ?? null) === v);
      return this;
    }
    insert(row: Row) {
      this.toInsert = { id: `${this.table}-${(tables[this.table] ??= []).length + 1}`, ...row };
      return this;
    }
    private rows() {
      if (this.toInsert) {
        tables[this.table].push(this.toInsert);
        return [this.toInsert];
      }
      return (tables[this.table] ?? []).filter((r) => this.filters.every((f) => f(r)));
    }
    maybeSingle() {
      return Promise.resolve({ data: this.rows()[0] ?? null, error: null });
    }
    single() {
      return this.maybeSingle();
    }
    then<A, B>(ok?: ((v: { data: unknown; error: null }) => A | PromiseLike<A>) | null, bad?: ((e: unknown) => B | PromiseLike<B>) | null) {
      return Promise.resolve({ data: this.rows(), error: null as null }).then(ok, bad);
    }
  }
  return { from: (t: string) => new Query(t) } as unknown as Db;
}

const order = (id: number, opts: { link?: string; codes?: string[]; quantity?: number; subtotal?: string }): ShopifyOrder => {
  const quantity = opts.quantity ?? 1;
  const list = (18.99 * quantity).toFixed(2);
  return {
    id,
    email: "buyer@example.test",
    total_line_items_price: list,
    current_subtotal_price: opts.subtotal ?? list,
    note_attributes: opts.link ? [{ name: "host", value: opts.link }] : [],
    discount_codes: (opts.codes ?? []).map((code) => ({ code })),
    shipping_address: { name: "Sam Buyer", address1: "1 Main", city: "Town", province_code: "CA", zip: "90001" },
    line_items: [{ variant_title: "Ship to me", quantity }],
  };
};

describe("recordOrder attribution (link only, code only, both)", () => {
  let tables: Record<string, Row[]>;
  beforeEach(() => {
    tables = {
      orders: [],
      hosts: [
        { id: "h1", code: "LINCOLN-7KX", discount_code: "MVHASSASSIN2027", boxes_enabled: true },
        { id: "h2", code: "ROOSEVELT-2AB", discount_code: "WV27SENIORS", boxes_enabled: true },
      ],
    };
  });
  const record = (o: ShopifyOrder) => recordOrder(fakeDb(tables), parseOrder(o)!);
  const saved = (id: number) => tables.orders.find((o) => o.shopify_order_id === String(id))!;

  it("link only: credited to the link's host, $2.50 per unit", async () => {
    await record(order(1, { link: "LINCOLN-7KX", quantity: 2 }));
    expect(saved(1)).toMatchObject({ host_id: "h1", attributed_by: "link", discount_code: null, host_cut_cents: 500, flag: null });
  });

  it("code only: credited to the code's host; 10% off isn't an unexpected price", async () => {
    await record(order(2, { codes: ["mvhassassin2027"], subtotal: "17.09" }));
    expect(saved(2)).toMatchObject({
      host_id: "h1",
      attributed_by: "code",
      discount_code: "MVHASSASSIN2027",
      host_cut_cents: 250,
      paid_cents: 1709,
      flag: null,
    });
  });

  it("both, same host: one order, one cut, via both", async () => {
    await record(order(3, { link: "LINCOLN-7KX", codes: ["MVHASSASSIN2027"], subtotal: "17.09" }));
    expect(tables.orders).toHaveLength(1);
    expect(saved(3)).toMatchObject({ host_id: "h1", attributed_by: "both", host_cut_cents: 250, flag: null });
  });

  it("both, different hosts: the link's host only, flagged host_conflict", async () => {
    await record(order(4, { link: "LINCOLN-7KX", codes: ["WV27SENIORS"], subtotal: "17.09" }));
    expect(tables.orders).toHaveLength(1);
    expect(saved(4)).toMatchObject({ host_id: "h1", attributed_by: "link", host_cut_cents: 250, flag: "host_conflict" });
  });

  it("the same webhook twice never double-counts", async () => {
    await record(order(5, { link: "LINCOLN-7KX", codes: ["MVHASSASSIN2027"] }));
    expect(await record(order(5, { link: "LINCOLN-7KX", codes: ["MVHASSASSIN2027"] }))).toEqual({ result: "duplicate" });
    expect(tables.orders).toHaveLength(1);
  });

  it("a non-host discount code: no host, no cut, flagged other_discount", async () => {
    await record(order(6, { codes: ["BLACKFRIDAY"], subtotal: "15.00" }));
    expect(saved(6)).toMatchObject({ host_id: null, attributed_by: null, host_cut_cents: 0, flag: "other_discount" });
  });

  it("no link, no code: no host", async () => {
    await record(order(7, {}));
    expect(saved(7)).toMatchObject({ host_id: null, attributed_by: null, host_cut_cents: 0, flag: null });
  });
});
