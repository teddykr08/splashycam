import { describe, expect, it } from "vitest";
import {
  boxState,
  classifyOrder,
  hostCutCents,
  orderPriceCents,
  payoutWeekStart,
  soloShipDate,
} from "./rules";

const d = (iso: string) => new Date(iso);

describe("prices", () => {
  it("School box $14.99 and Ship to me $19.99 per unit, quantity × unit price", () => {
    expect(orderPriceCents(1, "box")).toBe(1499);
    expect(orderPriceCents(1, "alone")).toBe(1999);
    expect(orderPriceCents(4, "box")).toBe(5996);
    expect(orderPriceCents(3, "alone")).toBe(5997);
  });

  it("rejects 0 or fractional quantities", () => {
    for (const bad of [0, -1, 1.5]) expect(() => orderPriceCents(bad, "box")).toThrow(RangeError);
  });
});

describe("incoming orders", () => {
  it("box order with a host joins the box", () => {
    expect(classifyOrder("box", true)).toEqual({ shipping: "box", flag: null });
  });

  it("box order without a host ships alone and is flagged", () => {
    expect(classifyOrder("box", false)).toEqual({ shipping: "alone", flag: "box_without_host" });
  });

  it("box order on a host with boxes off ships alone, flagged; solo cut", () => {
    expect(classifyOrder("box", true, false)).toEqual({ shipping: "alone", flag: "box_host_no_boxes" });
    expect(hostCutCents(1, "alone", true)).toBe(250);
    expect(classifyOrder("alone", true, false)).toEqual({ shipping: "alone", flag: null });
  });

  it("ship-to-me orders ship alone", () => {
    expect(classifyOrder("alone", true)).toEqual({ shipping: "alone", flag: null });
  });

  it("boxes not live: any School box order ships alone, flagged; Ship to me untouched", () => {
    expect(classifyOrder("box", true, true, false)).toEqual({ shipping: "alone", flag: "boxes_not_live" });
    expect(classifyOrder("box", false, true, false)).toEqual({ shipping: "alone", flag: "boxes_not_live" });
    expect(classifyOrder("alone", true, true, false)).toEqual({ shipping: "alone", flag: null });
  });
});

describe("host cut", () => {
  it("$5 per box unit, $2.50 per solo unit", () => {
    expect(hostCutCents(1, "box", true)).toBe(500);
    expect(hostCutCents(4, "box", true)).toBe(2000);
    expect(hostCutCents(1, "alone", true)).toBe(250);
    expect(hostCutCents(3, "alone", true)).toBe(750);
  });

  it("nothing without a host code", () => {
    expect(hostCutCents(2, "alone", false)).toBe(0);
  });

});

describe("box timing: it fills up, it doesn't run on a date", () => {
  const openedAt = d("2027-01-01T12:00:00Z");

  it("under 3: filling, then refunds after 10 days", () => {
    expect(boxState({ openedAt, filledAt: null }, d("2027-01-05T00:00:00Z"))).toEqual({ stage: "filling", at: d("2027-01-11T12:00:00Z") });
    expect(boxState({ openedAt, filledAt: null }, d("2027-01-11T12:00:00Z")).stage).toBe("refund");
  });

  it("3 in: 48 more hours, then it ships, however long it took to fill", () => {
    const filledAt = d("2027-01-11T11:00:00Z");
    expect(boxState({ openedAt, filledAt }, d("2027-01-13T10:59:00Z"))).toEqual({ stage: "closing", at: d("2027-01-13T11:00:00Z") });
    expect(boxState({ openedAt, filledAt }, d("2027-01-13T11:00:00Z")).stage).toBe("closed");
  });
});

describe("solo shipping", () => {
  it("next business day in shop time", () => {
    expect(soloShipDate(d("2027-01-04T15:00:00Z"))).toBe("2027-01-05"); // Mon → Tue
    expect(soloShipDate(d("2027-01-08T15:00:00Z"))).toBe("2027-01-11"); // Fri → Mon
    expect(soloShipDate(d("2027-01-09T15:00:00Z"))).toBe("2027-01-11"); // Sat → Mon
    expect(soloShipDate(d("2027-01-10T15:00:00Z"))).toBe("2027-01-11"); // Sun → Mon
  });

  it("uses the shop's date (US Pacific), not UTC's", () => {
    // Friday 11pm Pacific = Saturday 07:00 UTC → still Friday's order → Monday
    expect(soloShipDate(d("2027-01-09T07:00:00Z"))).toBe("2027-01-11");
    // Thursday 9pm Pacific = Friday 05:00 UTC → Thursday's order → Friday
    expect(soloShipDate(d("2027-01-08T05:00:00Z"))).toBe("2027-01-08");
  });
});

describe("payout weeks", () => {
  it("week starts Monday, US Pacific", () => {
    expect(payoutWeekStart(d("2027-01-06T15:00:00Z"))).toBe("2027-01-04"); // Wed
    expect(payoutWeekStart(d("2027-01-04T15:00:00Z"))).toBe("2027-01-04"); // Mon
    expect(payoutWeekStart(d("2027-01-10T15:00:00Z"))).toBe("2027-01-04"); // Sun
    expect(payoutWeekStart(d("2027-01-11T06:00:00Z"))).toBe("2027-01-04"); // Sun 10pm Pacific
  });
});
