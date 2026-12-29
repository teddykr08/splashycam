import { describe, expect, it } from "vitest";
import {
  buildShipQueue,
  inventory,
  makeHostCode,
  reservationsBySchool,
  unmatchedSchools,
  type AdminBox,
  type AdminHost,
  type AdminOrder,
} from "./admin-view";

const now = new Date("2027-03-20T20:00:00Z");
const host = (over: Partial<AdminHost>): AdminHost => ({
  id: "h1",
  name: "Jordan Park",
  email: "j@example.test",
  code: "LINCOLN-ABC",
  school: "Lincoln High",
  instagram: "jordan",
  venmo_handle: "jordan-p",
  boxes_enabled: true,
  game_starts_at: null,
  dashboard_token: "t".repeat(36),
  discount_code: null,
  ship_to: null,
  created_at: "2027-01-01T00:00:00Z",
  ...over,
});
const box = (over: Partial<AdminBox>): AdminBox => ({
  id: "b1",
  host_id: "h1",
  status: "open",
  opened_at: "2027-03-15T00:00:00Z",
  filled_at: null,
  shipped_at: null,
  delivered_at: null,
  tracking: null,
  ...over,
});
const order = (over: Partial<AdminOrder>): AdminOrder => ({
  id: "o1",
  shopify_order_id: "1",
  host_id: "h1",
  box_id: "b1",
  shipping: "box",
  units: 1,
  buyer_name: "Sam",
  buyer_email: "s@example.test",
  ship_to: null,
  status: "charged",
  paid_cents: 1500,
  host_cut_cents: 300,
  flag: null,
  pickup_code: "ABC123",
  handed_off_at: null,
  handoff_locked_at: null,
  buyer_response: "none",
  attributed_by: null,
  discount_code: null,
  shipped_at: null,
  tracking: null,
  payout_id: null,
  created_at: "2027-03-15T00:00:00Z",
  ...over,
});

describe("ship queue", () => {
  it("a box 48h past full is ready; a newer one is filling", () => {
    const q = buildShipQueue(
      [host({})],
      [box({ id: "old", filled_at: "2027-03-16T00:00:00Z" }), box({ id: "new", opened_at: "2027-03-19T00:00:00Z" })],
      [order({ id: "a", box_id: "old", units: 2 }), order({ id: "b", box_id: "old" }), order({ id: "c", box_id: "new" })],
      now,
    );
    expect(q.readyBoxes.map((r) => [r.box.id, r.orders, r.units])).toEqual([["old", 2, 3]]);
    expect(q.fillingBoxes.map((r) => [r.box.id, r.shipsAt])).toEqual([["new", "2027-03-29T00:00:00.000Z"]]);
  });

  it("shipped boxes without delivered_at are in transit", () => {
    const q = buildShipQueue([host({})], [box({ status: "shipped", shipped_at: "2027-03-18T00:00:00Z" })], [order({})], now);
    expect(q.inTransit).toHaveLength(1);
    expect(q.readyBoxes).toHaveLength(0);
  });

  it("solo orders not shipped yet, earliest ship date first; cancelled ignored", () => {
    const q = buildShipQueue(
      [host({})],
      [],
      [
        order({ id: "late", shipping: "alone", box_id: null, created_at: "2027-03-19T20:00:00Z" }),
        order({ id: "early", shipping: "alone", box_id: null, created_at: "2027-03-17T20:00:00Z" }),
        order({ id: "gone", shipping: "alone", box_id: null, status: "cancelled" }),
        order({ id: "sent", shipping: "alone", box_id: null, shipped_at: "2027-03-18T00:00:00Z" }),
      ],
      now,
    );
    expect(q.soloWaiting.map((s) => [s.order.id, s.shipDate])).toEqual([
      ["early", "2027-03-18"],
      ["late", "2027-03-22"],
    ]);
  });
});

describe("inventory", () => {
  it("made vs sold vs left, cancelled not counted", () => {
    expect(inventory(100, [order({ units: 3 }), order({ units: 2, status: "cancelled" }), order({ units: 1 })])).toEqual({
      made: 100,
      sold: 4,
      left: 96,
    });
  });
});

describe("host codes", () => {
  it("first real word of the school + 3 random characters", () => {
    expect(makeHostCode("Lincoln High School", () => 0)).toBe("LINCOLN-000");
    expect(makeHostCode("The Harker School", () => 31)).toBe("HARKER-ZZZ");
    expect(makeHostCode("St. Ignatius College Prep", () => 10)).toBe("ST-AAA");
    expect(makeHostCode("Woodrow Wilson Classical High", () => 1)).toBe("WOODROW-111");
    expect(makeHostCode("!!!", () => 2)).toBe("HOST-222");
  });
});

describe("reservationsBySchool", () => {
  const r = (id: string, school: string, at: string, delivery = "alone", host_id: string | null = null) => ({
    id,
    name: id,
    instagram: id,
    email: null,
    school,
    delivery,
    host_code: null,
    host_id,
    created_at: at,
  });

  it("groups case-insensitively, newest first, newest school first", () => {
    const groups = reservationsBySchool([
      r("a", "Lincoln High", "2026-12-01T10:00:00Z", "box"),
      r("b", "Roosevelt", "2026-12-02T10:00:00Z"),
      r("c", "lincoln high", "2026-12-03T10:00:00Z"),
    ]);
    expect(groups.map((g) => [g.school, g.rows.map((x) => x.id), g.box])).toEqual([
      ["lincoln high", ["c", "a"], 1],
      ["Roosevelt", ["b"], 0],
    ]);
  });

  it("nothing in, nothing out", () => {
    expect(reservationsBySchool([])).toEqual([]);
  });

  it("loose school names land in one group", () => {
    const groups = reservationsBySchool([r("a", "Lincoln High School", "2026-12-01T10:00:00Z"), r("b", "lincoln hs", "2026-12-02T10:00:00Z")]);
    expect(groups.map((g) => [g.school, g.rows.length])).toEqual([["lincoln hs", 2]]);
  });

  it("unmatched: no-link reservations whose school matches no host, near-duplicates side by side", () => {
    const hosts = [{ school: "Lincoln High" }, { school: null }];
    const list = unmatchedSchools(
      [
        r("a", "Lincoln High School", "2026-12-01T10:00:00Z"), // matches the host → not listed
        r("b", "Roosevelt HS", "2026-12-01T11:00:00Z"),
        r("c", "roosevelt", "2026-12-01T12:00:00Z"),
        r("d", "Rooseveldt", "2026-12-01T13:00:00Z"),
        r("e", "Anywhere", "2026-12-01T14:00:00Z", "box", "host-1"), // came through a link → not listed
      ],
      hosts,
    );
    expect(list).toEqual([
      { key: "rooseveldt", names: [{ school: "Rooseveldt", count: 1 }], total: 1 },
      { key: "roosevelt", names: [{ school: "Roosevelt HS", count: 1 }, { school: "roosevelt", count: 1 }], total: 2 },
    ]);
  });
});
