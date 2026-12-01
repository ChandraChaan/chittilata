import { describe, expect, it } from "vitest";
import { istDay, istHour, quietHours } from "../../src/game/admin";

// 2026-12-01T18:29:00Z is 23:59 in India; one minute later it is the 2nd.
const lateEvening = Date.UTC(2026, 11, 1, 18, 29);

describe("India time", () => {
  it("counts a day from midnight to midnight in India", () => {
    expect(istDay(lateEvening)).toBe("2026-12-01");
    expect(istDay(lateEvening + 60_000)).toBe("2026-12-02");
    expect(istHour(lateEvening)).toBe(23);
    expect(istHour(lateEvening + 60_000)).toBe(0);
  });

  it("is quiet from 9 PM to 7 AM", () => {
    const at = (h: number, m = 0) => Date.UTC(2026, 11, 1, h, m) - 5.5 * 3600 * 1000;
    expect(quietHours(at(20, 59))).toBe(false);
    expect(quietHours(at(21))).toBe(true);
    expect(quietHours(at(3))).toBe(true);
    expect(quietHours(at(6, 59))).toBe(true);
    expect(quietHours(at(7))).toBe(false);
    expect(quietHours(at(13))).toBe(false);
  });
});
