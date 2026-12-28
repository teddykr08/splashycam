import { describe, expect, it } from "vitest";
import { parseBoxForm } from "./school-box";

const NOW = new Date("2026-12-28T20:00:00Z");

describe("turning on a school box", () => {
  it("needs a school and a game more than a week away", () => {
    expect(parseBoxForm("  Malibu   High ", "2027-01-18", NOW)).toEqual({ ok: true, school: "Malibu High", gameStartsAt: "2027-01-19T06:59:00.000Z" });
    expect(parseBoxForm("", "2027-01-18", NOW).ok).toBe(false);
    expect(parseBoxForm("Malibu High", "", NOW).ok).toBe(false);
    expect(parseBoxForm("Malibu High", "2027-02-31", NOW).ok).toBe(false);
    expect(parseBoxForm("Malibu High", "2027-01-03", NOW).ok).toBe(false);
  });
});
