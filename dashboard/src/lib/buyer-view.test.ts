import { describe, expect, it } from "vitest";
import { buildBuyerView, type BuyerBoxRow, type BuyerOrderRow } from "./buyer-view";

const order = (over: Partial<BuyerOrderRow>): BuyerOrderRow => ({
  id: "o1",
  buyer_name: "Sam Lee",
  units: 1,
  shipping: "box",
  status: "charged",
  handed_off_at: null,
  buyer_response: "none",
  shipped_at: null,
  created_at: "2027-03-01T18:00:00Z",
  ...over,
});
const box = (over: Partial<BuyerBoxRow>): BuyerBoxRow => ({
  status: "open",
  opened_at: "2027-03-01T12:00:00Z",
  filled_at: null,
  shipped_at: null,
  delivered_at: null,
  ...over,
});
const now = new Date("2027-03-01T20:00:00Z");

describe("buyer view", () => {
  it("box filling: no date until it fills, no buttons yet", () => {
    const v = buildBuyerView(order({}), box({}), now);
    expect(v).toMatchObject({ firstName: "Sam", stage: "box_filling", canConfirm: false });
    expect(v.shipsBy).toBeNull();
    expect(buildBuyerView(order({}), box({ filled_at: "2027-03-02T12:00:00Z" }), now).shipsBy).toBe("2027-03-04T12:00:00.000Z");
  });

  it("box on the way, then at the host: nothing to answer until the rep marks them", () => {
    expect(buildBuyerView(order({}), box({ status: "shipped", shipped_at: "2027-03-04T00:00:00Z" }), now).stage).toBe("box_on_the_way");
    const v = buildBuyerView(order({}), box({ status: "shipped", delivered_at: "2027-03-07T00:00:00Z" }), now);
    expect(v).toMatchObject({ stage: "at_host", canConfirm: false });
  });

  it("marked by the rep: starts as yes, keeps a no", () => {
    const v = buildBuyerView(order({ handed_off_at: "2027-03-08T00:00:00Z", buyer_response: "none" }), box({}), now);
    expect(v).toMatchObject({ stage: "handed_off", canConfirm: true, response: "yes" });
    expect(buildBuyerView(order({ handed_off_at: "2027-03-08T00:00:00Z", buyer_response: "no" }), box({}), now).response).toBe("no");
  });

  it("ship to me: ship date, then yes / no 5 days after we mailed it, counted on day 10", () => {
    const solo = order({ shipping: "alone" });
    expect(buildBuyerView(solo, null, now)).toMatchObject({ stage: "solo_preparing", shipsBy: "2027-03-02", canConfirm: false, countsOn: null });
    expect(buildBuyerView(solo, null, new Date("2027-03-09T20:00:00Z"))).toMatchObject({ stage: "solo_preparing", shipsBy: null, canConfirm: false });
    const mailed = { ...solo, shipped_at: "2027-03-02T18:00:00Z" };
    expect(buildBuyerView(mailed, null, new Date("2027-03-03T20:00:00Z"))).toMatchObject({ stage: "solo_shipped", canConfirm: false, countsOn: "2027-03-12T18:00:00.000Z" });
    expect(buildBuyerView(mailed, null, new Date("2027-03-07T20:00:00Z")).canConfirm).toBe(true);
  });

  it("cancelled", () => {
    expect(buildBuyerView(order({ status: "cancelled" }), box({}), now)).toMatchObject({ stage: "cancelled", canConfirm: false });
  });
});
