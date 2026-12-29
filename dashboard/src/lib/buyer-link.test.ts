import { describe, expect, it } from "vitest";
import { newBuyerKey, parseBuyerKey } from "./buyer-link";

describe("buyer order page key", () => {
  it("random every time, and only that shape is accepted", () => {
    const key = newBuyerKey();
    expect(parseBuyerKey(key)).toBe(key);
    expect(newBuyerKey()).not.toBe(key);
    for (const bad of [null, "", "5550001", key.slice(1), `${key}a`, key.toUpperCase().replace(/^./, "Z")]) expect(parseBuyerKey(bad)).toBeNull();
  });
});
