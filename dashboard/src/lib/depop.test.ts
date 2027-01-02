import { describe, expect, it } from "vitest";
import { isDepop, parseDepopLink, parseDepopSale } from "./depop";
import { buildRepRows, type RepHost, type RepOrder } from "./reps";
import { buildTodos, type TodoOrder } from "./todo";

const get = (f: Record<string, string>) => (k: string) => f[k] ?? "";

describe("depop", () => {
  it("only takes links to a page on depop.com, and drops tracking junk", () => {
    expect(parseDepopLink("https://www.depop.com/products/tedyd-splashy-cam/?utm=x")).toBe("https://www.depop.com/products/tedyd-splashy-cam/");
    expect(parseDepopLink(" depop.com/tedyd ")).toBe("https://www.depop.com/tedyd");
    for (const bad of ["", "https://depop.com", "https://depop.com.evil.com/x", "https://a@depop.com/x", "javascript:alert(1)", "https://evil.com/depop.com"]) {
      expect(parseDepopLink(bad)).toBeNull();
    }
  });

  it("a sale: $9.99 each unless a price is typed", () => {
    expect(parseDepopSale(get({ buyer: "@sam", units: "2" }))).toEqual({ ok: true, sale: { buyer: "sam", units: 2, cents: 1998, hostId: null } });
    expect(parseDepopSale(get({ buyer: "sam", units: "1", price: "$11.99", host: "h1" }))).toMatchObject({ sale: { cents: 1199, hostId: "h1" } });
    expect(parseDepopSale(get({ units: "1" })).ok).toBe(false);
    expect(parseDepopSale(get({ buyer: "sam", units: "0" })).ok).toBe(false);
    expect(parseDepopSale(get({ buyer: "sam", units: "1", price: "ten" })).ok).toBe(false);
  });

  it("shows up to mail, then the rep is owed $2 ten days after it's mailed", () => {
    const order = {
      id: "o1", shopify_order_id: "depop-1", host_id: "h1", box_id: null, buyer_name: "@sam", buyer_email: "", units: 1, shipping: "alone" as const,
      status: "charged", handed_off_at: null, buyer_response: "none", flag: null, shipped_at: null as string | null, created_at: "2027-01-04T18:00:00Z", attributed_by: "code",
    };
    expect(isDepop(order.shopify_order_id)).toBe(true);
    const [todo] = buildTodos([order] as TodoOrder[], [], [], false, new Date("2027-01-04T19:00:00Z"));
    expect(todo).toMatchObject({ kind: "mail", people: [{ name: "@sam", depop: true, note: "Depop · mail by 2027-01-05" }] });
    const rep = (o: object, now: string) => buildRepRows([{ id: "h1" } as RepHost], [o as RepOrder], [], new Date(now))[0];
    const mailed = { ...order, shipped_at: "2027-01-05T18:00:00Z" };
    expect(rep(mailed, "2027-01-10T00:00:00Z")).toMatchObject({ dueCents: 0, pendingCents: 200 });
    expect(rep(mailed, "2027-01-16T00:00:00Z")).toMatchObject({ dueCents: 200 });
    expect(rep({ ...mailed, status: "cancelled" }, "2027-01-16T00:00:00Z")).toMatchObject({ dueCents: 0, units: 0 });
  });
});
