import { describe, expect, it } from "vitest";
import { COUNTED, editFlags, NOT_GIVEN, settle, type SettleRow } from "./settle";

const AT = "2027-01-10T00:00:00Z";
const row = (over: Partial<SettleRow> = {}): SettleRow => ({ shipping: "box", handed_off_at: null, buyer_response: "none", flag: null, shipped_at: "2027-01-01T00:00:00Z", ...over });
const late = new Date("2027-06-01T00:00:00Z");

describe("did they get it", () => {
  it("school box: never on its own, yes once the rep marks them", () => {
    expect(settle(row(), late)).toEqual({ state: "waiting", owed: false });
    expect(settle(row({ handed_off_at: AT }), late)).toEqual({ state: "yes", owed: true });
    expect(settle(row({ flag: NOT_GIVEN }), late)).toEqual({ state: "rep_no", owed: false });
  });
  it("mailed: yes 10 days after we mailed it, never before", () => {
    const mailed = row({ shipping: "alone" });
    expect(settle({ ...mailed, shipped_at: null }, late)).toEqual({ state: "waiting", owed: false });
    expect(settle(mailed, new Date("2027-01-10T23:00:00Z")).owed).toBe(false);
    expect(settle(mailed, new Date("2027-01-11T00:00:00Z"))).toEqual({ state: "yes", owed: true });
  });
  it("the buyer's no wins, and they can take it back", () => {
    for (const o of [row({ handed_off_at: AT }), row({ shipping: "alone" })]) {
      expect(settle({ ...o, buyer_response: "no" }, late)).toEqual({ state: "buyer_no", owed: false });
      expect(settle({ ...o, buyer_response: "yes" }, late)).toEqual({ state: "yes", owed: true });
    }
  });
  it("we can overrule a no", () => {
    expect(settle(row({ handed_off_at: AT, buyer_response: "no", flag: COUNTED }), late)).toEqual({ state: "us", owed: true });
  });
  it("flag list edits", () => {
    expect(editFlags("unexpected_price", [NOT_GIVEN])).toBe("unexpected_price,not_given");
    expect(editFlags("not_given", [], [NOT_GIVEN])).toBeNull();
  });
});
