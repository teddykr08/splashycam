import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { cancelOrder, recordOrder } from "./orders";
import { buildRepRows, type RepHost, type RepOrder } from "./reps";
import { closeBoxOffer, loadBoxes, loadBoxProgress, parseShipTo } from "./school-box";
import { parseOrder, type ShopifyOrder } from "./shopify";
import { loadTodos } from "./todo";
import { fakeDb, type Row } from "./testing/fake-db";

const HOST = { id: "h1", code: "MAL-7KX", discount_code: "MALIBU", school: "Malibu High", boxes_enabled: true, ship_to: null as unknown };
const ADDRESS = { name: "Max", address1: "1 Beach Rd", address2: "", city: "Malibu", state: "CA", zip: "90265" };

const boxOrder = (id: number, quantity: number): ShopifyOrder => ({
  id,
  email: `buyer${id}@example.test`,
  total_line_items_price: (14.99 * quantity).toFixed(2),
  current_subtotal_price: (14.99 * quantity).toFixed(2),
  note_attributes: [{ name: "host", value: "MAL-7KX" }],
  customer: { first_name: "Buyer", last_name: String(id) },
  line_items: [{ variant_title: "School box", quantity }],
});

describe("a school box, start to finish", () => {
  // Paused on the site, but the rules have to keep working for when they're back.
  beforeAll(() => void vi.stubEnv("SHOW_BOXES", "true"));
  afterAll(() => void vi.unstubAllEnvs());
  const setup = () => {
    const tables: Record<string, Row[]> = { hosts: [{ ...HOST }], orders: [], boxes: [], payouts: [] };
    const db = fakeDb(tables, {}, { defaults: { orders: () => ({ created_at: new Date().toISOString(), buyer_response: "none", handed_off_at: null, shipped_at: null }), boxes: () => ({ status: "open", opened_at: new Date().toISOString(), filled_at: null, delivered_at: null }) } });
    const host = tables.hosts[0] as typeof HOST;
    return { tables, db, host, buy: (id: number, qty: number) => recordOrder(db, parseOrder(boxOrder(id, qty))!) };
  };
  const later = (hours: number) => new Date(Date.now() + hours * 3_600_000);

  it("hidden until the rep accepts; 3 in starts 48h; then it closes, ships, and the next one can start", async () => {
    const { tables, db, host, buy } = setup();
    expect(await loadBoxProgress(db, host)).toBeNull(); // on, but not accepted
    host.ship_to = ADDRESS;
    expect(await loadBoxProgress(db, host)).toEqual({ units: 0, stage: "empty", at: null });

    expect(await buy(1, 1)).toMatchObject({ shipping: "box", flag: null });
    expect(tables.orders[0]).toMatchObject({ host_cut_cents: 500, ship_to: null, buyer_name: "Buyer 1" });
    expect(await loadBoxProgress(db, host)).toMatchObject({ units: 1, stage: "filling" });

    await buy(2, 2); // 3 mounts from 2 orders
    expect(await loadBoxProgress(db, host)).toMatchObject({ units: 3, stage: "closing" });
    await buy(3, 1); // a latecomer
    expect(await loadBoxProgress(db, host, later(47))).toMatchObject({ units: 4, stage: "closing" });
    expect(await loadBoxProgress(db, host, later(49))).toBeNull(); // closed to buyers

    const [ready] = await loadBoxes(db, later(49));
    expect(ready).toMatchObject({ stage: "closed", units: 4, cutCents: 2000, address: ["Max", "1 Beach Rd", "Malibu, CA 90265"] });

    tables.boxes[0].status = "shipped";
    expect(await loadBoxProgress(db, host, later(50))).toEqual({ units: 0, stage: "empty", at: null });
    for (const o of tables.orders) o.handed_off_at = "2027-01-10T00:00:00Z";
    expect(await loadBoxes(db)).toEqual([]);
  });

  it("the host sees the name typed for it, not the card's", async () => {
    const { tables, db, host } = setup();
    host.ship_to = ADDRESS;
    const order = boxOrder(9, 1);
    order.note_attributes!.push({ name: "for", value: "  Jake   Miller " });
    order.customer = { first_name: "Jake's", last_name: "Mom" };
    await recordOrder(db, parseOrder(order)!);
    expect(tables.orders[0].buyer_name).toBe("Jake Miller");
  });

  it("the rep's $5 is owed only once it's handed out, never on a refunded box", async () => {
    const { tables, db, host, buy } = setup();
    host.ship_to = ADDRESS;
    await buy(1, 1);
    const money = () => buildRepRows([{ id: "h1" } as RepHost], tables.orders as unknown as RepOrder[], [])[0];
    expect(money()).toMatchObject({ owedCents: 0, pendingCents: 500, dueCents: 0 });
    tables.orders[0].handed_off_at = "2027-01-10T00:00:00Z";
    expect(money()).toMatchObject({ owedCents: 500, pendingCents: 0, dueCents: 500 });
    tables.orders[0].handed_off_at = null;
    await cancelOrder(db, "1");
    expect(money()).toMatchObject({ owedCents: 0, pendingCents: 0, dueCents: 0 });
  });

  it("host backs out before it fills: refund now, late payers show up, and they're asked again next time", async () => {
    const { db, host, buy } = setup();
    host.ship_to = ADDRESS;
    await buy(1, 1);
    await closeBoxOffer(db, "h1");
    expect(host).toMatchObject({ boxes_enabled: false, ship_to: null });
    expect((await loadBoxes(db))[0].stage).toBe("hostout");
    await buy(2, 1); // was already at checkout
    expect(await loadTodos(db, false)).toMatchObject([{ kind: "stray", people: [{ name: "Buyer 2" }] }, { kind: "refund", people: [{ name: "Buyer 1" }] }]);
    await cancelOrder(db, "1");
    await cancelOrder(db, "2");
    expect(await loadBoxes(db)).toEqual([]);
    expect(await loadTodos(db, false)).toEqual([]);
  });

  it("turning off a full box still ships it", async () => {
    const { db, host, buy } = setup();
    host.ship_to = ADDRESS;
    await buy(1, 3);
    await closeBoxOffer(db, "h1");
    expect(host.ship_to).toEqual(ADDRESS);
    expect((await loadBoxes(db, later(49)))[0].stage).toBe("closed");
  });

  it("a shipped box stays up until everyone's marked; problems land on our list", async () => {
    const { tables, db, host, buy } = setup();
    host.ship_to = ADDRESS;
    for (const id of [1, 2, 3]) await buy(id, 1);
    Object.assign(tables.boxes[0], { status: "shipped", delivered_at: "2027-01-10T00:00:00Z" });
    for (const o of tables.orders) Object.assign(o, { buyer_response: "none", created_at: "2027-01-01T20:00:00Z" });
    const [a, b, c] = tables.orders;
    a.handed_off_at = b.handed_off_at = "2027-01-10T01:00:00Z"; // the rep marked them
    expect((await loadBoxes(db))[0].orders.map((o) => o.state)).toEqual(["yes", "yes", "waiting"]);
    b.buyer_response = "no";
    c.flag = "not_given";
    expect(await loadBoxes(db)).toEqual([]);
    expect((await loadTodos(db, false)).find((t) => t.kind === "no")?.people.map((p) => p.name)).toEqual(["Buyer 2", "Buyer 3"]);
    expect(buildRepRows([{ id: "h1" } as RepHost], tables.orders as unknown as RepOrder[], [])[0]).toMatchObject({ owedCents: 500, pendingCents: 1000 });
  });

  it("dropping back under 3 stops the countdown", async () => {
    const { db, host, buy } = setup();
    host.ship_to = ADDRESS;
    await buy(1, 1);
    await buy(2, 2);
    await cancelOrder(db, "2");
    expect(await loadBoxProgress(db, host)).toMatchObject({ units: 1, stage: "filling" });
  });

  it("never fills: refund, and once refunded the box starts fresh", async () => {
    const { tables, db, host, buy } = setup();
    host.ship_to = ADDRESS;
    await buy(1, 1);
    tables.boxes[0].opened_at = later(-11 * 24).toISOString();
    expect(await loadBoxProgress(db, host)).toBeNull();
    expect((await loadBoxes(db))[0].stage).toBe("refund");
    await cancelOrder(db, "1");
    expect(await loadBoxProgress(db, host)).toMatchObject({ units: 0, stage: "empty" });
    await buy(2, 1);
    expect(await loadBoxProgress(db, host)).toMatchObject({ units: 1, stage: "filling" });
  });

  it("the rep's address has to be a real one", () => {
    const form = (over: Partial<typeof ADDRESS>) => parseShipTo((k) => ({ ...ADDRESS, ...over })[k as keyof typeof ADDRESS] ?? "");
    expect(form({ state: "ca" })).toEqual({ ok: true, shipTo: ADDRESS });
    expect(form({ address1: " " }).ok).toBe(false);
    expect(form({ state: "Cali" }).ok).toBe(false);
    expect(form({ zip: "9026" }).ok).toBe(false);
  });
});
