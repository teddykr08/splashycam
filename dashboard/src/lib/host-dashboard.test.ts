import { describe, expect, it } from "vitest";
import { buildHostDashboard, dollars, type HostBoxRow, type HostOrderRow } from "./host-dashboard";

const now = new Date("2027-03-20T00:00:00Z");
const order = (over: Partial<HostOrderRow>): HostOrderRow => ({
  id: "o",
  buyer_name: "Sam",
  units: 1,
  shipping: "box",
  status: "charged",
  box_id: "b1",
  pickup_code: "ABC123",
  handed_off_at: null,
  handoff_locked_at: null,
  buyer_response: "none",
  flag: null,
  host_cut_cents: 300,
  shipped_at: null,
  created_at: "2027-03-18T00:00:00Z",
  ...over,
});
const openBox: HostBoxRow = { id: "b1", status: "open", opened_at: "2027-03-18T00:00:00Z", filled_at: null, delivered_at: null };

describe("host dashboard", () => {
  it("earned = delivered cuts, pending = the rest, cancelled ignored", () => {
    const d = buildHostDashboard(
      [
        order({ id: "a", handed_off_at: "2027-03-19T00:00:00Z" }), // owed
        order({ id: "b" }), // pending
        order({ id: "c", buyer_response: "yes" }), // owed
        order({ id: "d", status: "cancelled" }), // ignored
        order({ id: "e", shipping: "alone", box_id: null, pickup_code: null, host_cut_cents: 150 }), // pending: nobody said
      ],
      [openBox],
      [{ amount_cents: 300, paid_at: "2027-03-15T00:00:00Z" }, { amount_cents: 999, paid_at: null }],
      now,
    );
    expect(d.earnedCents).toBe(600);
    expect(d.pendingCents).toBe(450);
    expect(d.paidCents).toBe(300);
    expect(d.orders.map((o) => o.id)).not.toContain("d");
  });

  it("orders waiting for a handoff come first", () => {
    const here = { ...openBox, status: "shipped", delivered_at: "2027-03-19T00:00:00Z" };
    const d = buildHostDashboard(
      [
        order({ id: "done", handed_off_at: "2027-03-19T00:00:00Z", created_at: "2027-03-19T12:00:00Z" }),
        order({ id: "wait", created_at: "2027-03-18T00:00:00Z" }),
      ],
      [here],
      [],
      now,
    );
    expect(d.orders.map((o) => o.id)).toEqual(["wait", "done"]);
    expect(d.orders[0].needsHandoff).toBe(true);
    expect(d.orders[1].needsHandoff).toBe(false);
  });

  it("a locked order isn't offered for handoff", () => {
    const d = buildHostDashboard([order({ id: "x", handoff_locked_at: "2027-03-19T00:00:00Z" })], [openBox], [], now);
    expect(d.orders[0]).toMatchObject({ needsHandoff: false, locked: true });
  });

  it("open box: how many mounts are in, and what happens next", () => {
    const two = buildHostDashboard([order({ id: "a", units: 2 })], [openBox], [], now);
    expect(two.openBox).toEqual({ units: 2, stage: "filling", at: "2027-03-28T00:00:00.000Z" });
    const full = buildHostDashboard([order({ units: 3 })], [{ ...openBox, filled_at: "2027-03-19T00:00:00Z" }], [], now);
    expect(full.openBox).toEqual({ units: 3, stage: "closing", at: "2027-03-21T00:00:00.000Z" });
  });

  it("a shipped box shows until everything in it is handed out", () => {
    const shipped = { ...openBox, status: "shipped", delivered_at: "2027-03-19T00:00:00Z" };
    expect(buildHostDashboard([order({})], [shipped], [], now).incoming).toEqual([{ id: "b1", units: 1, arrived: true, left: 1 }]);
    expect(buildHostDashboard([order({ handed_off_at: "2027-03-19T01:00:00Z" })], [shipped], [], now).incoming).toEqual([]);
  });

  it("no open box → null", () => {
    expect(buildHostDashboard([], [], [], now).openBox).toBeNull();
  });

  it("formats dollars", () => {
    expect(dollars(1250)).toBe("$12.50");
    expect(dollars(0)).toBe("$0.00");
  });
});
