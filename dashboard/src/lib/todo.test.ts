import { describe, expect, it } from "vitest";
import { COUNTED, EMAILED, SORTED, STOCK_DONE } from "./settle";
import { buildTodos, type TodoBox, type TodoOrder, type TodoRep } from "./todo";

const now = new Date("2027-01-20T20:00:00Z"); // Wed noon in LA
const ago = (days: number) => new Date(now.getTime() - days * 86_400_000).toISOString();
const order = (over: Partial<TodoOrder> = {}): TodoOrder => ({
  id: "o1", shopify_order_id: "501", host_id: "h1", box_id: null, buyer_name: "Sam Lee", buyer_email: "sam@example.test", units: 1, shipping: "alone",
  status: "charged", handed_off_at: null, buyer_response: "none", flag: null, shipped_at: null, created_at: ago(0), ...over,
});
const inBox = (over: Partial<TodoOrder> = {}) => order({ shipping: "box", box_id: "b1", ...over });
const box = (over: Partial<TodoBox> = {}): TodoBox => ({ id: "b1", host_id: "h1", status: "open", opened_at: ago(5), filled_at: ago(4), shipped_at: null, delivered_at: null, ...over });
const rep = (over: Partial<TodoRep> = {}): TodoRep => ({
  id: "h1", discount_code: "MALIBU", instagram: "max", shopify_discount_id: "x", dueCents: 0, boxes_enabled: true,
  ship_to: { name: "Max", address1: "1 Beach Rd", address2: "", city: "Malibu", state: "CA", zip: "90265" }, ...over,
});
const kinds = (o: TodoOrder[], b: TodoBox[] = [], r: TodoRep[] = [rep()], live = true) => buildTodos(o, b, r, live, now).map((t) => t.kind);

describe("admin to-do list", () => {
  it("nothing going on: empty", () => {
    expect(kinds([])).toEqual([]);
    expect(kinds([order({ status: "cancelled" }), inBox({ status: "cancelled" })], [box()])).toEqual([]);
  });

  it("mailed orders: on the list until mailed, urgent once due", () => {
    expect(buildTodos([order()], [], [rep()], true, now)[0]).toMatchObject({ kind: "mail", urgent: false });
    expect(buildTodos([order({ created_at: ago(5) })], [], [rep()], true, now)[0].urgent).toBe(true);
    expect(kinds([order({ shipped_at: ago(1) })])).toEqual([]);
  });

  it("a box: ship it, then emails and stock, then chase the host", () => {
    const people = [inBox(), inBox({ id: "o2", units: 2 })];
    expect(kinds(people, [box({ filled_at: ago(1) })])).toEqual([]); // still open to join
    expect(buildTodos(people, [box()], [rep()], true, now)).toMatchObject([{ kind: "ship", units: 3, who: "MALIBU", address: ["Max", "1 Beach Rd", "Malibu, CA 90265"] }]);
    const shipped = box({ status: "shipped", shipped_at: ago(1) });
    expect(buildTodos(people, [shipped], [rep()], true, now)).toMatchObject([{ kind: "email", urgent: true }, { kind: "stock", units: 3 }]);
    const done = people.map((o) => ({ ...o, flag: `${EMAILED},${STOCK_DONE}` }));
    expect(kinds(done, [shipped])).toEqual([]);
    expect(kinds(done, [{ ...shipped, shipped_at: ago(8) }])).toEqual(["chase"]);
    const arrived = { ...shipped, shipped_at: ago(8), delivered_at: ago(4) };
    expect(buildTodos([{ ...done[0], handed_off_at: ago(3) }, done[1]], [arrived], [rep()], true, now)).toMatchObject([{ kind: "mark", people: [{ orderId: "o2" }] }]);
  });

  it("refunds: didn't fill in 10 days, or turned off before it filled", () => {
    expect(kinds([inBox()], [box({ opened_at: ago(11), filled_at: null })])).toEqual(["refund"]);
    expect(kinds([inBox()], [box({ filled_at: null })])).toEqual([]);
    expect(kinds([inBox()], [box({ filled_at: null })], [rep({ boxes_enabled: false, ship_to: null })])).toEqual(["refund"]);
  });

  it("paid while the box was off: its own item, not in the mail list", () => {
    expect(kinds([order({ flag: "box_host_no_boxes" })])).toEqual(["stray"]);
    expect(kinds([order({ flag: "box_host_no_boxes", shipped_at: ago(1) })])).toEqual([]);
  });

  it("somebody says they didn't get it: until we settle it", () => {
    const no = order({ shipped_at: ago(12), buyer_response: "no" });
    expect(kinds([no])).toEqual(["no"]);
    expect(kinds([{ ...no, flag: COUNTED }])).toEqual([]);
    expect(kinds([{ ...no, flag: SORTED }])).toEqual([]);
  });

  it("pay reps and finish codes, after the urgent things", () => {
    const reps = [rep({ dueCents: 500, shopify_discount_id: null })];
    expect(kinds([order({ flag: "boxes_not_live" })], [], reps)).toEqual(["stray", "pay", "code"]);
    expect(kinds([], [], reps, false)).toEqual(["pay"]);
  });
});
