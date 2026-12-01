import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { readFileSync } from "fs";
import { resolve } from "path";
import { doc, getDoc, serverTimestamp, setDoc, updateDoc, deleteDoc, Timestamp, writeBatch } from "firebase/firestore";
import { afterAll, beforeAll, beforeEach, describe, it } from "vitest";

let env: RulesTestEnvironment;
const ROOM = "room1";

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-chittilata-rules",
    firestore: { rules: readFileSync(resolve(__dirname, "../../../firestore.rules"), "utf8") },
  });
});

afterAll(async () => env?.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, "roomCodes/ABC234"), { roomId: ROOM });
    await setDoc(doc(db, `rooms/${ROOM}`), {
      code: "ABC234",
      hostUid: "host",
      status: "playing",
      memberUids: ["host", "alice", "bob"],
      totals: { host: 0, alice: 0, bob: 0 },
    });
    await setDoc(doc(db, `rooms/${ROOM}/rounds/g1r01`), { status: "exchange", currentUid: "alice", turnId: 3 });
    for (const uid of ["host", "alice", "bob"]) {
      await setDoc(doc(db, `rooms/${ROOM}/hands/${uid}`), {
        cards: [{ id: `${uid}1`, name: "RRR" }],
        character: { name: "Queen", points: 800 },
      });
    }
    await setDoc(doc(db, `rooms/${ROOM}/audit/a1`), { type: "deal" });
    await setDoc(doc(db, `rooms/${ROOM}/secrets/g1r01`), { deal: {}, characters: { c1: { name: "Queen" } } });
    await setDoc(doc(db, `rooms/${ROOM}/kqRounds/g1r01`), { status: "guessing", guesser: "alice" });
    for (const uid of ["host", "alice", "bob"]) {
      await setDoc(doc(db, `rooms/${ROOM}/kqRoles/${uid}`), { index: 1, name: "Queen" });
    }
  });
});

const as = (uid: string | null) =>
  uid ? env.authenticatedContext(uid).firestore() : env.unauthenticatedContext().firestore();

describe("room access", () => {
  it("members can read the room and its rounds", async () => {
    await assertSucceeds(getDoc(doc(as("alice"), `rooms/${ROOM}`)));
    await assertSucceeds(getDoc(doc(as("alice"), `rooms/${ROOM}/rounds/g1r01`)));
  });

  it("outsiders and signed-out users cannot read a room", async () => {
    await assertFails(getDoc(doc(as("mallory"), `rooms/${ROOM}`)));
    await assertFails(getDoc(doc(as("mallory"), `rooms/${ROOM}/rounds/g1r01`)));
    await assertFails(getDoc(doc(as(null), `rooms/${ROOM}`)));
  });

  it("nobody can read the room-code index", async () => {
    await assertFails(getDoc(doc(as("alice"), "roomCodes/ABC234")));
    await assertFails(getDoc(doc(as("mallory"), "roomCodes/ABC234")));
  });
});

describe("app config", () => {
  it("anyone, even before signing in, can read the update settings", async () => {
    await assertSucceeds(getDoc(doc(as(null), "config/app")));
    await assertSucceeds(getDoc(doc(as("mallory"), "config/app")));
  });

  it("nobody can change the update settings from the app", async () => {
    await assertFails(setDoc(doc(as("alice"), "config/app"), { minBuild: 0 }));
    await assertFails(setDoc(doc(as(null), "config/app"), { minBuild: 999 }));
  });
});

describe("spectators", () => {
  it("watchers read the room, rounds and chat, can chat, but never see hands", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), `rooms/${ROOM}`), { spectatorUids: ["watcher"] });
    });
    const w = as("watcher");
    await assertSucceeds(getDoc(doc(w, `rooms/${ROOM}`)));
    await assertSucceeds(getDoc(doc(w, `rooms/${ROOM}/rounds/g1r01`)));
    await assertFails(getDoc(doc(w, `rooms/${ROOM}/hands/alice`)));
    await assertFails(getDoc(doc(w, `rooms/${ROOM}/hands/watcher`)));
    await assertSucceeds(
      setDoc(doc(w, `rooms/${ROOM}/chat/watcher`), { id: "abc", kind: "emoji", code: "laugh", to: null, at: serverTimestamp() }),
    );
    await assertFails(
      setDoc(doc(w, `rooms/${ROOM}/chat/watcher`), {
        id: "abd", kind: "text", code: "text", text: "hi all", to: null, at: serverTimestamp(),
      }),
    );
    await assertFails(getDoc(doc(as("mallory"), `rooms/${ROOM}`)));
  });
});

describe("reports", () => {
  const report = (extra: Record<string, unknown> = {}) => ({
    reporter: "alice",
    roomId: ROOM,
    target: "bob",
    targetName: "Bob",
    messageId: "k3x9a",
    text: "something rude",
    reason: "abusive",
    at: serverTimestamp(),
    ...extra,
  });

  it("anyone in the room can report someone else; nobody can read reports back", async () => {
    await assertSucceeds(setDoc(doc(as("alice"), "reports/r1"), report()));
    await assertSucceeds(setDoc(doc(as("alice"), "reports/r2"), report({ messageId: null, text: null })));
    await assertFails(getDoc(doc(as("alice"), "reports/r1")));
    await assertFails(getDoc(doc(as("bob"), "reports/r1")));
    await assertFails(updateDoc(doc(as("alice"), "reports/r1"), { reason: "spam" }));
    await assertFails(deleteDoc(doc(as("alice"), "reports/r1")));
  });

  it("rejects forged reporters, outsiders, self-reports, fake times and extra fields", async () => {
    await assertFails(setDoc(doc(as("bob"), "reports/r1"), report()));
    await assertFails(setDoc(doc(as("mallory"), "reports/r1"), report({ reporter: "mallory" })));
    await assertFails(setDoc(doc(as("alice"), "reports/r1"), report({ target: "alice" })));
    await assertFails(setDoc(doc(as("alice"), "reports/r1"), report({ at: Timestamp.fromMillis(1) })));
    await assertFails(setDoc(doc(as("alice"), "reports/r1"), report({ text: "x".repeat(201) })));
    await assertFails(setDoc(doc(as("alice"), "reports/r1"), report({ extra: true })));
    await assertFails(setDoc(doc(as(null), "reports/r1"), report()));
  });
});

describe("groups", () => {
  it("only members read a group and its seasons; nobody writes them", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "groups/g1"), { name: "Family", memberUids: ["alice"] });
      await setDoc(doc(ctx.firestore(), "groups/g1/seasons/2026-11"), { points: { alice: 10 } });
    });
    await assertSucceeds(getDoc(doc(as("alice"), "groups/g1")));
    await assertSucceeds(getDoc(doc(as("alice"), "groups/g1/seasons/2026-11")));
    await assertFails(getDoc(doc(as("mallory"), "groups/g1")));
    await assertFails(getDoc(doc(as("mallory"), "groups/g1/seasons/2026-11")));
    await assertFails(setDoc(doc(as("alice"), "groups/g1/seasons/2026-11"), { points: { alice: 99999 } }));
    await assertFails(getDoc(doc(as("alice"), "groupCodes/ABC234")));
  });
});

describe("dumb charades", () => {
  it("everyone sees the choices; only the actor sees the movie", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `rooms/${ROOM}/charades/g1r01`), { actor: "alice", options: ["A", "B"] });
      await setDoc(doc(ctx.firestore(), `rooms/${ROOM}/cards/alice`), { movie: "A" });
    });
    await assertSucceeds(getDoc(doc(as("bob"), `rooms/${ROOM}/charades/g1r01`)));
    await assertSucceeds(getDoc(doc(as("alice"), `rooms/${ROOM}/cards/alice`)));
    await assertFails(getDoc(doc(as("bob"), `rooms/${ROOM}/cards/alice`)));
    await assertFails(setDoc(doc(as("bob"), `rooms/${ROOM}/charades/g1r01`), { guesses: { bob: 0 } }));
  });
});

describe("push tokens", () => {
  it("a player can save and remove only their own token", async () => {
    await assertSucceeds(setDoc(doc(as("alice"), "pushTokens/alice"), { token: "t1", updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as("alice"), "pushTokens/bob"), { token: "t1", updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as("alice"), "pushTokens/alice"), { token: "t1", updatedAt: serverTimestamp(), x: 1 }));
    await assertSucceeds(deleteDoc(doc(as("alice"), "pushTokens/alice")));
  });

  it("nobody can read tokens, not even their own", async () => {
    await assertFails(getDoc(doc(as("alice"), "pushTokens/alice")));
    await assertFails(getDoc(doc(as("bob"), "pushTokens/alice")));
  });
});

describe("private hands", () => {
  it("a player can read only their own hand", async () => {
    await assertSucceeds(getDoc(doc(as("alice"), `rooms/${ROOM}/hands/alice`)));
    await assertFails(getDoc(doc(as("alice"), `rooms/${ROOM}/hands/bob`)));
  });

  it("the host gets no access to other players' hands", async () => {
    await assertFails(getDoc(doc(as("host"), `rooms/${ROOM}/hands/alice`)));
  });

  it("nobody can write a hand, even their own", async () => {
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/hands/alice`), { cards: [] }));
    await assertFails(updateDoc(doc(as("alice"), `rooms/${ROOM}/hands/alice`), { character: null }));
    await assertFails(deleteDoc(doc(as("alice"), `rooms/${ROOM}/hands/bob`)));
  });

  it("the audit log is unreadable", async () => {
    await assertFails(getDoc(doc(as("host"), `rooms/${ROOM}/audit/a1`)));
  });

  it("undealt slips and sealed character chits are unreadable by everyone", async () => {
    for (const u of ["host", "alice", "bob"]) {
      await assertFails(getDoc(doc(as(u), `rooms/${ROOM}/secrets/g1r01`)));
      await assertFails(setDoc(doc(as(u), `rooms/${ROOM}/secrets/g1r01`), { deal: {} }));
    }
  });
});

describe("King & Queen privacy", () => {
  it("members read the public round; outsiders cannot", async () => {
    await assertSucceeds(getDoc(doc(as("bob"), `rooms/${ROOM}/kqRounds/g1r01`)));
    await assertFails(getDoc(doc(as("mallory"), `rooms/${ROOM}/kqRounds/g1r01`)));
  });

  it("a secret role is readable only by its owner, never the host", async () => {
    await assertSucceeds(getDoc(doc(as("alice"), `rooms/${ROOM}/kqRoles/alice`)));
    await assertFails(getDoc(doc(as("alice"), `rooms/${ROOM}/kqRoles/bob`)));
    await assertFails(getDoc(doc(as("host"), `rooms/${ROOM}/kqRoles/alice`)));
    await assertFails(getDoc(doc(as("mallory"), `rooms/${ROOM}/kqRoles/mallory`)));
  });

  it("clients cannot change roles, guesses or turns", async () => {
    await assertFails(updateDoc(doc(as("alice"), `rooms/${ROOM}/kqRoles/alice`), { index: 0, name: "King" }));
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/kqRoles/bob`), { index: 3 }));
    await assertFails(updateDoc(doc(as("alice"), `rooms/${ROOM}/kqRounds/g1r01`), { guesser: "bob" }));
    await assertFails(updateDoc(doc(as("host"), `rooms/${ROOM}/kqRounds/g1r01`), { status: "revealed" }));
  });
});

describe("game state is server-only", () => {
  it("players cannot change scores, order, status or turn", async () => {
    const db = as("alice");
    await assertFails(updateDoc(doc(db, `rooms/${ROOM}`), { "totals.alice": 99999 }));
    await assertFails(updateDoc(doc(db, `rooms/${ROOM}`), { hostUid: "alice" }));
    await assertFails(updateDoc(doc(db, `rooms/${ROOM}`), { memberUids: ["alice"] }));
    await assertFails(updateDoc(doc(db, `rooms/${ROOM}/rounds/g1r01`), { currentUid: "bob" }));
    await assertFails(updateDoc(doc(db, `rooms/${ROOM}/rounds/g1r01`), { winner: { uid: "alice" } }));
    await assertFails(setDoc(doc(db, `rooms/${ROOM}/rounds/g1r02`), { status: "exchange" }));
  });

  it("the host cannot write game state either", async () => {
    await assertFails(updateDoc(doc(as("host"), `rooms/${ROOM}`), { status: "finished" }));
  });

  it("nobody can create rooms or codes directly", async () => {
    await assertFails(setDoc(doc(as("alice"), "rooms/fake"), { memberUids: ["alice"] }));
    await assertFails(setDoc(doc(as("alice"), "roomCodes/ZZZZZZ"), { roomId: "fake" }));
  });
});

describe("presence", () => {
  it("a member can write their own heartbeat with server time", async () => {
    await assertSucceeds(
      setDoc(doc(as("alice"), `rooms/${ROOM}/presence/alice`), { lastSeen: serverTimestamp(), state: "foreground" }),
    );
    await assertSucceeds(getDoc(doc(as("bob"), `rooms/${ROOM}/presence/alice`)));
  });

  it("cannot impersonate, fake the time, add fields, or join by writing presence", async () => {
    await assertFails(
      setDoc(doc(as("alice"), `rooms/${ROOM}/presence/bob`), { lastSeen: serverTimestamp(), state: "foreground" }),
    );
    await assertFails(
      setDoc(doc(as("alice"), `rooms/${ROOM}/presence/alice`), {
        lastSeen: Timestamp.fromMillis(Date.now() + 1e9),
        state: "foreground",
      }),
    );
    await assertFails(
      setDoc(doc(as("alice"), `rooms/${ROOM}/presence/alice`), {
        lastSeen: serverTimestamp(),
        state: "foreground",
        score: 1,
      }),
    );
    await assertFails(
      setDoc(doc(as("mallory"), `rooms/${ROOM}/presence/mallory`), { lastSeen: serverTimestamp(), state: "foreground" }),
    );
  });
});

describe("quick chat", () => {
  const msg = (extra: Record<string, unknown> = {}) => ({
    id: "k3x9a",
    kind: "emoji",
    code: "laugh",
    to: null,
    at: serverTimestamp(),
    ...extra,
  });

  it("a member can send a preset emoji, phrase or nudge that the room can read", async () => {
    await assertSucceeds(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg()));
    await assertSucceeds(getDoc(doc(as("bob"), `rooms/${ROOM}/chat/alice`)));
    await assertSucceeds(setDoc(doc(as("bob"), `rooms/${ROOM}/chat/bob`), msg({ kind: "phrase", code: "hurry" })));
    await assertSucceeds(setDoc(doc(as("host"), `rooms/${ROOM}/chat/host`), msg({ kind: "nudge", code: "nudge", to: "alice" })));
    await assertFails(getDoc(doc(as("mallory"), `rooms/${ROOM}/chat/alice`)));
  });

  it("rejects free text, fake times, impersonation, outsiders and unknown targets", async () => {
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg({ code: "Hello there!" })));
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg({ text: "hi" })));
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg({ id: "Hello there" })));
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg({ kind: "message" })));
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg({ at: Timestamp.fromMillis(1) })));
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/bob`), msg()));
    await assertFails(setDoc(doc(as("mallory"), `rooms/${ROOM}/chat/mallory`), msg()));
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg({ kind: "nudge", to: "mallory" })));
    await assertFails(deleteDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`)));
  });

  it("friends can send short text messages; strangers at public tables cannot", async () => {
    const text = { kind: "text", code: "text", text: "Who has the fourth RRR? 👀" };
    await assertSucceeds(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg(text)));
    await assertFails(setDoc(doc(as("bob"), `rooms/${ROOM}/chat/bob`), msg({ ...text, text: "" })));
    await assertFails(setDoc(doc(as("bob"), `rooms/${ROOM}/chat/bob`), msg({ ...text, text: "x".repeat(81) })));
    await assertFails(setDoc(doc(as("bob"), `rooms/${ROOM}/chat/bob`), msg({ kind: "emoji", text: "sneaky" })));
    await env.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), `rooms/${ROOM}`), { public: true });
    });
    await assertFails(setDoc(doc(as("bob"), `rooms/${ROOM}/chat/bob`), msg(text)));
    await assertSucceeds(setDoc(doc(as("bob"), `rooms/${ROOM}/chat/bob`), msg()));
  });

  it("chat history rides along with the throttled latest message, never alone", async () => {
    const history = { uid: "alice", kind: "text", code: "text", text: "hello", at: serverTimestamp() };
    // Alone: refused (no matching latest-message write in the batch).
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/messages/k3x9a`), history));
    const alice = as("alice");
    const ok = writeBatch(alice);
    ok.set(doc(alice, `rooms/${ROOM}/chat/alice`), msg({ kind: "text", code: "text", text: "hello" }));
    ok.set(doc(alice, `rooms/${ROOM}/messages/k3x9a`), history);
    await assertSucceeds(ok.commit());
    await assertSucceeds(getDoc(doc(as("bob"), `rooms/${ROOM}/messages/k3x9a`)));
    await assertFails(getDoc(doc(as("mallory"), `rooms/${ROOM}/messages/k3x9a`)));
    // Mismatched ids, another player's uid, or edits: refused.
    const bob = as("bob");
    const bad = writeBatch(bob);
    bad.set(doc(bob, `rooms/${ROOM}/chat/bob`), msg({ id: "b1" }));
    bad.set(doc(bob, `rooms/${ROOM}/messages/b2`), { uid: "bob", kind: "emoji", code: "laugh", at: serverTimestamp() });
    await assertFails(bad.commit());
    const forged = writeBatch(bob);
    forged.set(doc(bob, `rooms/${ROOM}/chat/bob`), msg({ id: "b3" }));
    forged.set(doc(bob, `rooms/${ROOM}/messages/b3`), { uid: "alice", kind: "emoji", code: "laugh", at: serverTimestamp() });
    await assertFails(forged.commit());
    await assertFails(updateDoc(doc(as("alice"), `rooms/${ROOM}/messages/k3x9a`), { text: "edited" }));
    await assertFails(deleteDoc(doc(as("alice"), `rooms/${ROOM}/messages/k3x9a`)));
  });

  it("allows at most one message per second per player", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `rooms/${ROOM}/chat/alice`), { id: "a1", kind: "emoji", code: "fire", to: null, at: Timestamp.now() });
      await setDoc(doc(ctx.firestore(), `rooms/${ROOM}/chat/bob`), {
        id: "b1",
        kind: "emoji",
        code: "fire",
        to: null,
        at: Timestamp.fromMillis(Date.now() - 5000),
      });
    });
    await assertFails(setDoc(doc(as("alice"), `rooms/${ROOM}/chat/alice`), msg()));
    await assertSucceeds(setDoc(doc(as("bob"), `rooms/${ROOM}/chat/bob`), msg()));
  });
});

describe("cloud profiles (users/{uid})", () => {
  // Linking Google to the anonymous player adds a google.com identity.
  const google = (uid: string) =>
    env
      .authenticatedContext(uid, {
        firebase: { sign_in_provider: "google.com", identities: { "google.com": ["1234"] } },
      })
      .firestore();
  const guest = (uid: string) =>
    env.authenticatedContext(uid, { firebase: { sign_in_provider: "anonymous", identities: {} } }).firestore();
  const profile = (extra: Record<string, unknown> = {}) => ({
    name: "Chandra",
    avatar: "🦁",
    counters: { games: 3, xp: 250, kings: 1 },
    badges: ["first_game", "king"],
    seen: ["game:r1:1", "game:r2:1"],
    history: [{ key: "r1-1", playedAt: "2026-11-19T10:00:00.000Z", rounds: 5, category: "hollywood", standings: [] }],
    updatedAt: serverTimestamp(),
    ...extra,
  });

  it("a Google player can write and read their own profile", async () => {
    await assertSucceeds(setDoc(doc(google("alice"), "users/alice"), profile()));
    await assertSucceeds(getDoc(doc(google("alice"), "users/alice")));
    await assertSucceeds(setDoc(doc(google("alice"), "users/alice"), profile({ counters: { games: 4 } })));
    // Name and avatar are optional.
    await assertSucceeds(setDoc(doc(google("alice"), "users/alice"), profile({ name: null, avatar: null })));
  });

  it("nobody else can read or write it, and guests have no cloud profile", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "users/alice"), { counters: {}, badges: [], seen: [], history: [] });
    });
    await assertFails(getDoc(doc(google("bob"), "users/alice")));
    await assertFails(setDoc(doc(google("bob"), "users/alice"), profile()));
    await assertFails(getDoc(doc(as("alice"), "users/alice")));
    await assertFails(getDoc(doc(guest("alice"), "users/alice")));
    await assertFails(setDoc(doc(guest("alice"), "users/alice"), profile()));
    await assertFails(getDoc(doc(as(null), "users/alice")));
  });

  it("enforces the schema", async () => {
    const db = google("alice");
    const bad: Record<string, unknown>[] = [
      { extra: true },
      { counters: { games: -1 } },
      { counters: { games: 1.5 } },
      { counters: { games: "3" } },
      { counters: { cheats: 1 } },
      { counters: { xp: 2_000_000_000 } },
      { counters: "lots" },
      { badges: "king" },
      { badges: Array.from({ length: 31 }, (_, i) => `b${i}`) },
      { seen: Array.from({ length: 301 }, (_, i) => `k${i}`) },
      { history: Array.from({ length: 51 }, () => ({})) },
      { name: "x".repeat(33) },
      { name: 7 },
      { avatar: "🦁".repeat(20) },
      { updatedAt: Timestamp.fromMillis(0) },
    ];
    for (const b of bad) await assertFails(setDoc(doc(db, "users/alice"), profile(b)));
    const { history: _h, ...missing } = profile();
    await assertFails(setDoc(doc(db, "users/alice"), missing));
  });

  it("the app cannot delete it (the deleteAccount function does)", async () => {
    await assertSucceeds(setDoc(doc(google("alice"), "users/alice"), profile()));
    await assertFails(deleteDoc(doc(google("alice"), "users/alice")));
  });
});

describe("owner console (admins)", () => {
  const boss = () => env.authenticatedContext("boss", { admin: true }).firestore();
  const listed = () => as("listed");
  const google = (uid: string) =>
    env
      .authenticatedContext(uid, {
        firebase: { sign_in_provider: "google.com", identities: { "google.com": ["1234"] } },
      })
      .firestore();

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "admins/listed"), {});
      await setDoc(doc(db, "reports/r1"), { reporter: "alice", target: "bob", reason: "abusive" });
      await setDoc(doc(db, "feedback/f1"), { uid: "alice", kind: "idea", text: "more games", status: "new" });
      await setDoc(doc(db, "metrics/2026-12-01"), { active: 5 });
      await setDoc(doc(db, "campaigns/c1"), { title: "Hi" });
      await setDoc(doc(db, "adminLog/l1"), { action: "config" });
      await setDoc(doc(db, "entitlements/alice"), { premium: true, until: null });
      await setDoc(doc(db, "users/alice"), { counters: {}, badges: [], seen: [], history: [] });
    });
  });

  it("an admin, by claim or by the admins list, reads what players cannot", async () => {
    for (const path of ["reports/r1", "feedback/f1", "metrics/2026-12-01", "campaigns/c1", "adminLog/l1", "entitlements/alice", "users/alice"]) {
      await assertSucceeds(getDoc(doc(boss(), path)));
      await assertSucceeds(getDoc(doc(listed(), path)));
      await assertFails(getDoc(doc(as("bob"), path)));
      await assertFails(getDoc(doc(as(null), path)));
    }
    // A claim that only looks like one doesn't count.
    const fake = env.authenticatedContext("mallory", { admin: "true" }).firestore();
    await assertFails(getDoc(doc(fake, "reports/r1")));
  });

  it("nobody can make themselves an admin; a player can see only their own entry", async () => {
    await assertFails(setDoc(doc(as("mallory"), "admins/mallory"), {}));
    await assertFails(setDoc(doc(boss(), "admins/mallory"), {}));
    await assertFails(deleteDoc(doc(boss(), "admins/listed")));
    await assertSucceeds(getDoc(doc(listed(), "admins/listed")));
    await assertFails(getDoc(doc(as("bob"), "admins/listed")));
  });

  it("an admin marks reports and feedback as handled, and nothing more", async () => {
    await assertSucceeds(updateDoc(doc(boss(), "reports/r1"), { status: "done", note: "warned" }));
    await assertSucceeds(updateDoc(doc(listed(), "feedback/f1"), { status: "seen" }));
    await assertFails(updateDoc(doc(boss(), "reports/r1"), { reason: "nothing" }));
    await assertFails(updateDoc(doc(boss(), "feedback/f1"), { status: "whatever" }));
    await assertFails(updateDoc(doc(boss(), "feedback/f1"), { status: "done", note: "x".repeat(301) }));
    await assertFails(updateDoc(doc(as("alice"), "feedback/f1"), { status: "done" }));
    await assertSucceeds(deleteDoc(doc(boss(), "feedback/f1")));
    await assertSucceeds(deleteDoc(doc(boss(), "reports/r1")));
  });

  it("an admin still cannot write game data, settings, counts or entitlements directly", async () => {
    await assertFails(setDoc(doc(boss(), "config/app"), { minBuild: 99 }));
    await assertFails(setDoc(doc(boss(), "entitlements/boss"), { premium: true }));
    await assertFails(setDoc(doc(boss(), "metrics/2026-12-01"), { active: 0 }));
    await assertFails(setDoc(doc(boss(), "campaigns/c2"), { title: "x" }));
    await assertFails(updateDoc(doc(boss(), `rooms/${ROOM}`), { status: "finished" }));
    await assertFails(getDoc(doc(boss(), `rooms/${ROOM}/hands/alice`)));
    await assertFails(setDoc(doc(boss(), "users/alice"), { counters: {}, badges: [], seen: [], history: [], updatedAt: serverTimestamp() }));
  });

  it("a player reads their own entitlement and cannot grant themselves Premium", async () => {
    await assertSucceeds(getDoc(doc(as("alice"), "entitlements/alice")));
    await assertSucceeds(getDoc(doc(as("bob"), "entitlements/bob")));
    await assertFails(getDoc(doc(as("bob"), "entitlements/alice")));
    await assertFails(setDoc(doc(as("bob"), "entitlements/bob"), { premium: true, until: null }));
    await assertFails(updateDoc(doc(as("alice"), "entitlements/alice"), { until: null }));
    await assertFails(deleteDoc(doc(as("alice"), "entitlements/alice")));
  });

  it("the daily streak and the new counters are part of the cloud profile", async () => {
    const profile = (extra: Record<string, unknown> = {}) => ({
      name: "Chandra",
      avatar: "🦁",
      counters: { games: 3, xp: 250, dailyClaims: 5, bestStreak: 5, puzzles: 2, missions: 4 },
      badges: ["first_game", "streak_3"],
      seen: ["daily:2026-12-01"],
      history: [],
      daily: { last: "2026-12-01", streak: 5 },
      updatedAt: serverTimestamp(),
      ...extra,
    });
    await assertSucceeds(setDoc(doc(google("carol"), "users/carol"), profile()));
    const { daily: _d, ...without } = profile();
    await assertSucceeds(setDoc(doc(google("carol"), "users/carol"), without));
    for (const daily of [{ last: "yesterday", streak: 1 }, { last: "2026-12-01", streak: -1 }, { last: "2026-12-01", streak: 1.5 }, { last: "2026-12-01" }, { last: "2026-12-01", streak: 1, extra: 1 }, "5"]) {
      await assertFails(setDoc(doc(google("carol"), "users/carol"), profile({ daily })));
    }
  });
});

describe("feedback", () => {
  const feedback = (extra: Record<string, unknown> = {}) => ({
    uid: "alice",
    kind: "idea",
    text: "Please add a Hindi movie list",
    build: 14,
    status: "new",
    at: serverTimestamp(),
    ...extra,
  });

  it("anyone signed in can send feedback but not read it back", async () => {
    await assertSucceeds(setDoc(doc(as("alice"), "feedback/f1"), feedback()));
    const { build: _b, ...noBuild } = feedback({ kind: "praise" });
    await assertSucceeds(setDoc(doc(as("alice"), "feedback/f2"), noBuild));
    await assertFails(getDoc(doc(as("alice"), "feedback/f1")));
    await assertFails(updateDoc(doc(as("alice"), "feedback/f1"), { text: "changed" }));
    await assertFails(deleteDoc(doc(as("alice"), "feedback/f1")));
  });

  it("rejects forged senders, odd kinds, long or empty text, fake times and extra fields", async () => {
    const bad: Record<string, unknown>[] = [
      { uid: "bob" },
      { kind: "spam" },
      { text: "" },
      { text: "x".repeat(501) },
      { text: 7 },
      { status: "done" },
      { at: Timestamp.fromMillis(1) },
      { build: -1 },
      { build: "14" },
      { extra: true },
    ];
    for (const b of bad) await assertFails(setDoc(doc(as("alice"), "feedback/fx"), feedback(b)));
    await assertFails(setDoc(doc(as(null), "feedback/fx"), feedback()));
  });
});
