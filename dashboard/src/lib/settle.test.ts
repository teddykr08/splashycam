import { describe, expect, it } from "vitest";
import { COUNTED, editFlags, NO_CODE, NOT_GIVEN, settle, type SettleRow } from "./settle";

const AT = "2027-01-10T00:00:00Z";
const box = (over: Partial<SettleRow> = {}): SettleRow => ({ shipping: "box", handed_off_at: null, buyer_response: "none", flag: null, ...over });

describe("who gets believed", () => {
  it("silence never counts, box or shipped", () => {
    expect(settle(box())).toEqual({ state: "waiting", owed: false });
    expect(settle(box({ shipping: "alone" }))).toEqual({ state: "waiting", owed: false });
  });
  it("the buyer: code or 'got it'", () => {
    expect(settle(box({ handed_off_at: AT }))).toEqual({ state: "code", owed: true });
    expect(settle(box({ buyer_response: "yes" }))).toEqual({ state: "buyer_yes", owed: true });
    expect(settle(box({ shipping: "alone", buyer_response: "yes" })).owed).toBe(true);
  });
  it("the rep alone counts, until the buyer says no", () => {
    const repOnly = box({ handed_off_at: AT, flag: NO_CODE });
    expect(settle(repOnly)).toEqual({ state: "rep_only", owed: true });
    expect(settle({ ...repOnly, buyer_response: "no" })).toEqual({ state: "buyer_no", owed: false });
    expect(settle(box({ flag: NOT_GIVEN }))).toEqual({ state: "rep_no", owed: false });
    expect(settle(box({ flag: NOT_GIVEN, buyer_response: "yes" })).owed).toBe(true);
  });
  it("a typed code beats a buyer who says no", () => {
    expect(settle(box({ handed_off_at: AT, buyer_response: "no" }))).toEqual({ state: "disputed", owed: true });
  });
  it("we can always settle it", () => {
    expect(settle(box({ buyer_response: "no", flag: `${NO_CODE},${COUNTED}` }))).toEqual({ state: "us", owed: true });
    expect(settle(box({ shipping: "alone", flag: COUNTED })).owed).toBe(true);
  });
  it("flag list edits", () => {
    expect(editFlags("unexpected_price,no_code", [NOT_GIVEN], [NO_CODE])).toBe("unexpected_price,not_given");
    expect(editFlags("no_code", [], [NO_CODE])).toBeNull();
    expect(editFlags("a", ["a"])).toBe("a");
  });
});
