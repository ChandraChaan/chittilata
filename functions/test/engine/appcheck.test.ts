import { describe, expect, it } from "vitest";
import { allowed, enforcementReader } from "../../src/game/appcheck";

describe("App Check enforcement", () => {
  it("lets every request through until tokens are required", () => {
    expect(allowed(false, false)).toBe(true);
    expect(allowed(true, false)).toBe(true);
    expect(allowed(true, true)).toBe(true);
    expect(allowed(false, true)).toBe(false);
  });

  it("reads the switch at most once a minute per instance", async () => {
    let clock = 0;
    let value = false;
    let reads = 0;
    const required = enforcementReader(
      async () => {
        reads++;
        return value;
      },
      () => clock,
      60_000,
    );
    expect(await required()).toBe(false);
    value = true;
    clock = 59_000;
    expect(await required()).toBe(false);
    expect(reads).toBe(1);
    clock = 61_000;
    expect(await required()).toBe(true);
    expect(reads).toBe(2);
  });

  it("keeps the last answer when the setting can't be read", async () => {
    let clock = 0;
    let fail = false;
    const required = enforcementReader(
      async () => {
        if (fail) throw new Error("offline");
        return true;
      },
      () => clock,
      1000,
    );
    // Never read yet and failing: nobody is locked out.
    fail = true;
    expect(await required()).toBe(false);
    fail = false;
    clock = 2000;
    expect(await required()).toBe(true);
    fail = true;
    clock = 4000;
    expect(await required()).toBe(true);
  });
});
