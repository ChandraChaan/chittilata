import { deleteApp, getApps, initializeApp } from "firebase-admin/app";
import { getFirestore, Firestore, Timestamp } from "firebase-admin/firestore";
import type { Messaging } from "firebase-admin/messaging";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { seededRng } from "../../src/engine";
import * as ops from "../../src/game/ops";
import * as admin from "../../src/game/admin";
import { deleteAccount } from "../../src/game/account";

const PROJECT = "demo-chittilata-admin";
let db: Firestore;
// 2026-12-01 12:00 in India: a normal afternoon.
let clock = Date.UTC(2026, 11, 1, 6, 30);
const deps = (): ops.Deps => ({ db, now: () => clock, rng: seededRng(1) });

/** Records what would be sent; `fail` makes the next send throw that code. */
function fakeMessaging() {
  const sent: Record<string, unknown>[] = [];
  const m = {
    sent,
    fail: null as string | null,
    async send(msg: Record<string, unknown>) {
      if (m.fail) {
        const code = m.fail;
        m.fail = null;
        throw Object.assign(new Error(code), { code });
      }
      sent.push(msg);
      return "id";
    },
  };
  return m;
}
const asMessaging = (m: ReturnType<typeof fakeMessaging>) => m as unknown as Messaging;

beforeAll(() => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) throw new Error("Run via firebase emulators:exec");
  db = getFirestore(initializeApp({ projectId: PROJECT }, "admin-test"));
});

afterAll(async () => {
  for (const app of getApps()) await deleteApp(app);
});

beforeEach(async () => {
  clock = Date.UTC(2026, 11, 1, 6, 30);
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, {
    method: "DELETE",
  });
});

describe("who is an admin", () => {
  it("the admin claim or an admins/{uid} document, nothing else", async () => {
    expect(await admin.isAdmin(db, undefined)).toBe(false);
    expect(await admin.isAdmin(db, { uid: "alice", token: {} })).toBe(false);
    expect(await admin.isAdmin(db, { uid: "alice", token: { admin: "true" } })).toBe(false);
    expect(await admin.isAdmin(db, { uid: "alice", token: { admin: true } })).toBe(true);
    await db.doc("admins/bob").set({});
    expect(await admin.isAdmin(db, { uid: "bob", token: {} })).toBe(true);
    await expect(admin.requireAdmin(db, { uid: "alice" })).rejects.toMatchObject({ code: "permission-denied" });
    await expect(admin.requireAdmin(db, { uid: "bob" })).resolves.toBeUndefined();
  });
});

describe("daily counts", () => {
  it("a check-in adds to today's total and to its app build, in India time", async () => {
    await admin.checkIn(deps(), "alice", { build: 14 }, true);
    await admin.checkIn(deps(), "bob", { build: 14 });
    await admin.checkIn(deps(), "carol", { build: 13 });
    await admin.checkIn(deps(), "dave", { build: "nonsense" });
    await admin.bump(db, clock, { games: 1, players: 4 });
    const day = (await db.doc("metrics/2026-12-01").get()).data()!;
    expect(day).toMatchObject({ active: 4, verified: 1, games: 1, players: 4, builds: { "14": 2, "13": 1 } });
    // Nothing about who checked in is kept.
    expect(JSON.stringify(day)).not.toContain("alice");
    clock = Date.UTC(2026, 11, 1, 18, 31); // past midnight in India
    await admin.checkIn(deps(), "alice", { build: 14 });
    expect((await db.doc("metrics/2026-12-02").get()).data()).toMatchObject({ active: 1 });
  });

  it("the overview adds everything up", async () => {
    await ops.createRoom(deps(), "host", { name: "Host" });
    await db.doc("rooms/busy").set({ status: "playing" });
    await db.doc("rooms/voting").set({ status: "tiebreakVote" });
    await db.doc("rooms/over").set({ status: "finished" });
    await db.doc("users/alice").set({ counters: { games: 3 }, updatedAt: Timestamp.fromMillis(clock) });
    await db.doc("pushTokens/alice").set({ token: "t" });
    await db.doc("reports/r1").set({ reason: "abusive" });
    await db.doc("reports/r2").set({ reason: "spam", status: "done" });
    await db.doc("feedback/f1").set({ status: "new", text: "love it" });
    await db.doc("feedback/f2").set({ status: "done", text: "bug" });
    await admin.setPremium(deps(), "boss", { uid: "alice", days: 30 });
    await admin.checkIn(deps(), "alice", { build: 14 });
    const o = await admin.overview(deps());
    expect(o).toMatchObject({ users: 1, pushTokens: 1, lobbies: 1, playing: 2, reportsOpen: 1, feedbackNew: 1, premium: 1 });
    expect(o.days).toEqual([{ day: "2026-12-01", active: 1, verified: 0, rooms: 0, games: 0, players: 0 }]);
  });
});

describe("Premium grants", () => {
  it("grants for a number of days, for good, and revokes", async () => {
    const r = await admin.setPremium(deps(), "boss", { uid: "alice", days: 30, note: "tester" });
    expect(r).toMatchObject({ premium: true, until: clock + 30 * 86_400_000 });
    let e = (await db.doc("entitlements/alice").get()).data()!;
    expect(e).toMatchObject({ premium: true, source: "admin", by: "boss", note: "tester" });
    expect(e.until.toMillis()).toBe(clock + 30 * 86_400_000);

    await admin.setPremium(deps(), "boss", { uid: "alice", days: null });
    e = (await db.doc("entitlements/alice").get()).data()!;
    expect(e).toMatchObject({ premium: true, until: null });

    await admin.setPremium(deps(), "boss", { uid: "alice", revoke: true });
    e = (await db.doc("entitlements/alice").get()).data()!;
    expect(e).toMatchObject({ premium: false, until: null });
    const logged = (await db.collection("adminLog").get()).docs.map((d) => d.data().action).sort();
    expect(logged).toEqual(["premium.grant", "premium.grant", "premium.revoke"]);
  });

  it("refuses nonsense", async () => {
    for (const bad of [{}, { uid: "" }, { uid: "a/b", days: 3 }, { uid: "alice", days: 0 }, { uid: "alice", days: 1.5 }, { uid: "alice", days: 99999 }]) {
      await expect(admin.setPremium(deps(), "boss", bad)).rejects.toMatchObject({ code: "invalid-argument" });
    }
  });

  it("deleting an account removes its entitlement", async () => {
    await admin.setPremium(deps(), "boss", { uid: "alice", days: 30 });
    await deleteAccount(deps(), "alice", async () => {});
    expect((await db.doc("entitlements/alice").get()).exists).toBe(false);
  });
});

describe("app settings", () => {
  it("saves a clean config document", async () => {
    await admin.setConfig(deps(), "boss", {
      minBuild: 12,
      latestBuild: "14",
      message: "  New: daily chits!  ",
      updateUrl: "",
      announcement: "Diwali tables tonight",
      premium: true,
      extra: "ignored",
    });
    expect((await db.doc("config/app").get()).data()).toEqual({
      minBuild: 12,
      latestBuild: 14,
      message: "New: daily chits!",
      updateUrl: null,
      announcement: "Diwali tables tonight",
      premium: true,
      dailyPush: true,
      enforceAppCheck: false,
    });
  });

  it("refuses a config that would lock everyone out or link somewhere odd", async () => {
    await expect(admin.setConfig(deps(), "boss", { minBuild: 20, latestBuild: 14 })).rejects.toMatchObject({ code: "invalid-argument" });
    await expect(admin.setConfig(deps(), "boss", { minBuild: -1 })).rejects.toMatchObject({ code: "invalid-argument" });
    await expect(admin.setConfig(deps(), "boss", { latestBuild: 1.5 })).rejects.toMatchObject({ code: "invalid-argument" });
    await expect(admin.setConfig(deps(), "boss", { updateUrl: "http://example.com" })).rejects.toMatchObject({ code: "invalid-argument" });
    expect((await db.doc("config/app").get()).exists).toBe(false);
  });
});

describe("requiring the genuine app", () => {
  it("is off until switched on from the console, and can be switched off again", async () => {
    const { loadEnforcement } = await import("../../src/game/appcheck");
    const required = loadEnforcement(db);
    expect(await required()).toBe(false);
    await admin.setConfig(deps(), "boss", { enforceAppCheck: true });
    expect(await required()).toBe(true);
    // Anything but a real true leaves it off.
    await admin.setConfig(deps(), "boss", { enforceAppCheck: "true" });
    expect(await required()).toBe(false);
  });
});

describe("players", () => {
  const users: Record<string, admin.AuthUser> = {
    alice: { uid: "alice", email: "alice@example.com", displayName: "Alice A", anonymous: false },
    guest1: { uid: "guest1", anonymous: true },
  };
  const find: admin.FindAuthUser = async (by) => Object.values(users).find((u) => u.uid === by.uid || (by.email && u.email === by.email)) ?? null;

  it("finds a player by id or by email, with profile, Premium and push", async () => {
    await db.doc("users/alice").set({
      name: "Alice",
      avatar: "🦁",
      counters: { xp: 450, games: 7, bestStreak: 9 },
      daily: { last: "2026-12-01", streak: 4 },
      updatedAt: Timestamp.fromMillis(clock),
    });
    await db.doc("pushTokens/alice").set({ token: "t" });
    await admin.setPremium(deps(), "boss", { uid: "alice", days: 7 });
    for (const query of ["alice", "Alice@Example.com"]) {
      const r = await admin.findPlayer(deps(), find, { query });
      expect(r).toMatchObject({
        found: true,
        player: { uid: "alice", name: "Alice", xp: 450, games: 7, streak: 4, bestStreak: 9, email: "alice@example.com", guest: false, hasPush: true, entitlement: { premium: true } },
      });
    }
    expect(await admin.findPlayer(deps(), find, { query: "guest1" })).toMatchObject({ found: true, player: { guest: true, name: null, hasPush: false, entitlement: { premium: false } } });
    expect(await admin.findPlayer(deps(), find, { query: "nobody" })).toEqual({ found: false });
    await expect(admin.findPlayer(deps(), find, { query: " " })).rejects.toMatchObject({ code: "invalid-argument" });
  });

  it("lists the most recently active signed-in players", async () => {
    await db.doc("users/old").set({ name: "Old", counters: {}, updatedAt: Timestamp.fromMillis(clock - 86_400_000) });
    await db.doc("users/new").set({ name: "New", counters: { xp: 10 }, updatedAt: Timestamp.fromMillis(clock) });
    await admin.setPremium(deps(), "boss", { uid: "new", days: null });
    const { players } = await admin.recentPlayers(deps());
    expect(players.map((p) => p.uid)).toEqual(["new", "old"]);
    expect(players[0].entitlement.premium).toBe(true);
    expect(players[1].entitlement.premium).toBe(false);
  });
});

describe("notifications", () => {
  it("a dry run only counts; a real send goes to the topic and is logged", async () => {
    await db.doc("pushTokens/alice").set({ token: "ta" });
    await db.doc("pushTokens/bob").set({ token: "tb" });
    const m = fakeMessaging();
    const dry = await admin.sendPush(deps(), asMessaging(m), "boss", { title: "Hello", body: "New game mode!", dryRun: true });
    expect(dry).toMatchObject({ dryRun: true, reach: 2 });
    expect(m.sent).toHaveLength(0);

    const real = await admin.sendPush(deps(), asMessaging(m), "boss", { title: "Hello", body: "New game mode!" });
    expect(real).toMatchObject({ dryRun: false, reach: 2 });
    expect(m.sent).toHaveLength(1);
    expect(m.sent[0]).toMatchObject({ topic: "all", notification: { title: "Hello", body: "New game mode!" } });
    const campaigns = (await db.collection("campaigns").get()).docs.map((d) => d.data());
    expect(campaigns).toHaveLength(1);
    expect(campaigns[0]).toMatchObject({ title: "Hello", audience: { type: "all" }, by: "boss", status: "sent", reach: 2 });
  });

  it("to one player it uses their token, and forgets a dead one", async () => {
    await db.doc("pushTokens/alice").set({ token: "ta" });
    const m = fakeMessaging();
    await admin.sendPush(deps(), asMessaging(m), "boss", { title: "Hi", body: "Thanks for the feedback", uid: "alice" });
    expect(m.sent[0]).toMatchObject({ token: "ta" });
    await expect(admin.sendPush(deps(), asMessaging(m), "boss", { title: "Hi", body: "x", uid: "nobody" })).rejects.toMatchObject({ code: "failed-precondition" });

    m.fail = "messaging/registration-token-not-registered";
    await expect(admin.sendPush(deps(), asMessaging(m), "boss", { title: "Hi", body: "again", uid: "alice" })).rejects.toMatchObject({ code: "failed-precondition" });
    expect((await db.doc("pushTokens/alice").get()).exists).toBe(false);
  });

  it("does not wake everyone at night unless told to", async () => {
    clock = Date.UTC(2026, 11, 1, 17, 0); // 10:30 PM in India
    const m = fakeMessaging();
    await expect(admin.sendPush(deps(), asMessaging(m), "boss", { title: "Hello", body: "Late news" })).rejects.toMatchObject({ code: "failed-precondition" });
    expect(m.sent).toHaveLength(0);
    await admin.sendPush(deps(), asMessaging(m), "boss", { title: "Hello", body: "Late news", force: true });
    expect(m.sent).toHaveLength(1);
  });

  it("needs a title and a message", async () => {
    const m = fakeMessaging();
    await expect(admin.sendPush(deps(), asMessaging(m), "boss", { title: "", body: "x" })).rejects.toMatchObject({ code: "invalid-argument" });
    await expect(admin.sendPush(deps(), asMessaging(m), "boss", { title: "x" })).rejects.toMatchObject({ code: "invalid-argument" });
  });

  it("the evening reminder goes to the daily topic unless switched off", async () => {
    const m = fakeMessaging();
    expect(await admin.dailyReminder(db, asMessaging(m), clock)).toEqual({ sent: true });
    expect(m.sent[0]).toMatchObject({ topic: "daily" });
    await admin.setConfig(deps(), "boss", { dailyPush: false });
    expect(await admin.dailyReminder(db, asMessaging(m), clock)).toEqual({ sent: false });
    expect(m.sent).toHaveLength(1);
  });
});
