import { describe, expect, it } from "vitest";
import { buildBuyerView, type BuyerBoxRow, type BuyerOrderRow } from "./buyer-view";

const order = (over: Partial<BuyerOrderRow>): BuyerOrderRow => ({
  id: "o1",
  buyer_name: "Sam Lee",
  units: 1,
  shipping: "box",
  status: "charged",
  pickup_code: "ABC123",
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
  it("box filling: no code yet, no date until it fills, no buttons yet", () => {
    const v = buildBuyerView(order({}), box({}), now);
    expect(v).toMatchObject({ firstName: "Sam", stage: "box_filling", pickupCode: null, canConfirm: false });
    expect(v.shipsBy).toBeNull();
    expect(buildBuyerView(order({}), box({ filled_at: "2027-03-02T12:00:00Z" }), now).shipsBy).toBe("2027-03-04T12:00:00.000Z");
  });

  it("box on the way, then at the host (buttons appear)", () => {
    expect(buildBuyerView(order({}), box({ status: "shipped", shipped_at: "2027-03-04T00:00:00Z" }), now).stage).toBe("box_on_the_way");
    const v = buildBuyerView(order({}), box({ status: "shipped", delivered_at: "2027-03-07T00:00:00Z" }), now);
    expect(v).toMatchObject({ stage: "at_host", canConfirm: true, pickupCode: "ABC123" });
  });

  it("handed off → buttons, keeps their answer", () => {
    const v = buildBuyerView(order({ handed_off_at: "2027-03-08T00:00:00Z", buyer_response: "yes" }), box({}), now);
    expect(v).toMatchObject({ stage: "handed_off", canConfirm: true, pickupCode: null, response: "yes" });
  });

  it("ship to me: no pickup code; ship date, then buttons once shipped", () => {
    const solo = order({ shipping: "alone", pickup_code: null });
    const v = buildBuyerView(solo, null, now);
    expect(v).toMatchObject({ stage: "solo_preparing", pickupCode: null, shipsBy: "2027-03-02", canConfirm: false });
    expect(buildBuyerView(solo, null, new Date("2027-03-03T20:00:00Z"))).toMatchObject({ stage: "solo_shipped", canConfirm: true });
  });

  it("cancelled", () => {
    expect(buildBuyerView(order({ status: "cancelled" }), box({}), now)).toMatchObject({ stage: "cancelled", canConfirm: false });
  });
});
