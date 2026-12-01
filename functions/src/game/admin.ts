import { FieldValue, Timestamp, type Firestore } from "firebase-admin/firestore";
import type { Messaging } from "firebase-admin/messaging";
import { GameError } from "../engine";
import type { Deps } from "./ops";
import { fail } from "./ops";

/**
 * The owner console's server side. A caller is an admin when their sign-in
 * carries the `admin` custom claim (functions/scripts/set-admin.mjs) or a
 * document exists at `admins/{uid}` (added by hand in the Firebase console).
 * Neither can be written from the app. firestore.rules has the same check.
 */
export interface Caller {
  uid: string;
  token?: Record<string, unknown>;
}

export async function isAdmin(db: Firestore, caller: Caller | undefined): Promise<boolean> {
  if (!caller) return false;
  if (caller.token?.admin === true) return true;
  return (await db.doc(`admins/${caller.uid}`).get()).exists;
}

export async function requireAdmin(db: Firestore, caller: Caller | undefined) {
  if (!(await isAdmin(db, caller))) throw new GameError("permission-denied", "Admins only.");
}

/** The calendar day in India (`YYYY-MM-DD`), which daily counts are kept by. */
export function istDay(nowMs: number): string {
  return new Date(nowMs + 5.5 * 3600 * 1000).toISOString().slice(0, 10);
}

/** The hour of the day in India, 0-23. */
export function istHour(nowMs: number): number {
  return new Date(nowMs + 5.5 * 3600 * 1000).getUTCHours();
}

const str = (v: unknown, max: number): string | null => {
  if (typeof v !== "string") return null;
  const t = v.trim();
  return t.length === 0 ? null : t.slice(0, max);
};

const obj = (v: unknown): Record<string, unknown> => (v && typeof v === "object" ? (v as Record<string, unknown>) : {});

// ---------- anonymous daily counts ----------

/** Adds to today's counts in `metrics/{day}`. Never fails the caller. */
export async function bump(db: Firestore, nowMs: number, add: Record<string, number>) {
  try {
    const patch: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(add)) patch[k] = FieldValue.increment(v);
    await db.doc(`metrics/${istDay(nowMs)}`).set(patch, { merge: true });
  } catch {
    // Counts are nice to have; the game never waits on them.
  }
}

/**
 * "The app was opened today": the phone calls this at most once a day.
 * Only today's totals change (how many opens, and on which app build);
 * nothing about the player is stored.
 */
export async function checkIn(deps: Deps, _uid: string, data: unknown, verified = false) {
  const build = Number(obj(data).build);
  const add: Record<string, number> = { active: 1 };
  // Opens that came with a valid App Check token: when this is close to
  // `active`, requiring tokens will lock hardly anyone out.
  if (verified) add.verified = 1;
  if (Number.isInteger(build) && build > 0 && build < 1_000_000) add[`builds.${build}`] = 1;
  const patch: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(add)) patch[k] = FieldValue.increment(v);
  // update() reads "builds.13" as a nested field; set() would not.
  const ref = deps.db.doc(`metrics/${istDay(deps.now())}`);
  try {
    await ref.update(patch);
  } catch {
    await ref.set({ active: 0 }, { merge: true });
    await ref.update(patch);
  }
  return { ok: true };
}

// ---------- overview ----------

const PLAYING = ["playing", "tiebreakVote"];

export async function overview(deps: Deps) {
  const { db } = deps;
  const count = async (q: FirebaseFirestore.Query) => (await q.count().get()).data().count;
  const [users, pushTokens, groups, lobbies, rooms, reports, reportsDone, feedbackNew, premium, days] = await Promise.all([
    count(db.collection("users")),
    count(db.collection("pushTokens")),
    count(db.collection("groups")),
    count(db.collection("rooms").where("status", "==", "lobby")),
    count(db.collection("rooms").where("status", "in", PLAYING)),
    count(db.collection("reports")),
    count(db.collection("reports").where("status", "==", "done")),
    count(db.collection("feedback").where("status", "==", "new")),
    count(db.collection("entitlements").where("premium", "==", true)),
    // The last 14 days (ascending: Firestore can't scan document ids backwards).
    db
      .collection("metrics")
      .orderBy("__name__")
      .startAt(istDay(deps.now() - 13 * 86_400_000))
      .limit(14)
      .get(),
  ]);
  return {
    users,
    pushTokens,
    groups,
    lobbies,
    playing: rooms,
    reportsOpen: reports - reportsDone,
    feedbackNew,
    premium,
    // Newest first.
    days: [...days.docs].reverse().map((d) => {
      const m = d.data();
      const n = (v: unknown) => (typeof v === "number" ? v : 0);
      return { day: d.id, active: n(m.active), verified: n(m.verified), rooms: n(m.rooms), games: n(m.games), players: n(m.players) };
    }),
  };
}

// ---------- players ----------

/** What the console needs from Firebase Auth (injected so tests need none). */
export interface AuthUser {
  uid: string;
  email?: string;
  displayName?: string;
  anonymous: boolean;
  createdAt?: string;
  lastSignInAt?: string;
}
export type FindAuthUser = (by: { uid?: string; email?: string }) => Promise<AuthUser | null>;

function entitlementView(m: FirebaseFirestore.DocumentData | undefined) {
  if (!m) return { premium: false, until: null, source: null, note: null };
  const until = m.until instanceof Timestamp ? m.until.toMillis() : null;
  return { premium: m.premium === true, until, source: m.source ?? null, note: m.note ?? null };
}

function profileView(uid: string, m: FirebaseFirestore.DocumentData | undefined) {
  const c = obj(m?.counters);
  const n = (v: unknown) => (typeof v === "number" ? v : 0);
  return {
    uid,
    name: typeof m?.name === "string" ? m.name : null,
    avatar: typeof m?.avatar === "string" ? m.avatar : null,
    xp: n(c.xp),
    games: n(c.games),
    bestStreak: n(c.bestStreak),
    streak: n(obj(m?.daily).streak),
    lastDaily: typeof obj(m?.daily).last === "string" ? obj(m?.daily).last : null,
    updatedAt: m?.updatedAt instanceof Timestamp ? m.updatedAt.toMillis() : null,
  };
}

/** Looks a player up by player id or by Google email. */
export async function findPlayer(deps: Deps, findAuthUser: FindAuthUser, data: unknown) {
  const query = str(obj(data).query, 200);
  if (!query) return fail("invalid-argument", "Enter a player ID or an email address.");
  const user = await findAuthUser(query.includes("@") ? { email: query.toLowerCase() } : { uid: query });
  if (!user) return { found: false };
  const { db } = deps;
  const [profile, ent, token] = await Promise.all([
    db.doc(`users/${user.uid}`).get(),
    db.doc(`entitlements/${user.uid}`).get(),
    db.doc(`pushTokens/${user.uid}`).get(),
  ]);
  return {
    found: true,
    player: {
      ...profileView(user.uid, profile.data()),
      email: user.email ?? null,
      googleName: user.displayName ?? null,
      guest: user.anonymous,
      createdAt: user.createdAt ?? null,
      lastSignInAt: user.lastSignInAt ?? null,
      hasPush: token.exists,
      entitlement: entitlementView(ent.data()),
    },
  };
}

/** The signed-in players whose profile changed most recently. */
export async function recentPlayers(deps: Deps) {
  const snap = await deps.db.collection("users").orderBy("updatedAt", "desc").limit(40).get();
  const ents = snap.empty ? [] : await deps.db.getAll(...snap.docs.map((d) => deps.db.doc(`entitlements/${d.id}`)));
  return {
    players: snap.docs.map((d, i) => ({ ...profileView(d.id, d.data()), entitlement: entitlementView(ents[i]?.data()) })),
  };
}

async function log(deps: Deps, by: string, action: string, detail: Record<string, unknown>) {
  await deps.db.collection("adminLog").add({ by, action, detail, at: Timestamp.fromMillis(deps.now()) });
}

/**
 * Grants or removes Premium for a player: `{ uid, days }` (a whole number of
 * days from now, or null for no end date) or `{ uid, revoke: true }`.
 */
export async function setPremium(deps: Deps, adminUid: string, data: unknown) {
  const d = obj(data);
  const uid = str(d.uid, 128);
  if (!uid || uid.includes("/")) return fail("invalid-argument", "Choose a player.");
  const revoke = d.revoke === true;
  const days = d.days == null ? null : Number(d.days);
  if (!revoke && days !== null && (!Number.isInteger(days) || days < 1 || days > 3660)) {
    return fail("invalid-argument", "Days must be a whole number from 1 to 3660.");
  }
  const until = revoke || days === null ? null : Timestamp.fromMillis(deps.now() + days * 24 * 3600 * 1000);
  await deps.db.doc(`entitlements/${uid}`).set({
    premium: !revoke,
    until,
    source: "admin",
    by: adminUid,
    note: str(d.note, 200),
    updatedAt: Timestamp.fromMillis(deps.now()),
  });
  await log(deps, adminUid, revoke ? "premium.revoke" : "premium.grant", { uid, days });
  return { ok: true, premium: !revoke, until: until?.toMillis() ?? null };
}

// ---------- app settings ----------

/**
 * Saves `config/app`: update prompts, the home-screen announcement, whether
 * the Premium page is shown, whether the evening reminder goes out, and
 * whether game calls must carry an App Check token (see appcheck.ts).
 * Everyone can read this document, so it holds nothing private.
 */
export async function setConfig(deps: Deps, adminUid: string, data: unknown) {
  const d = obj(data);
  const build = (v: unknown, name: string) => {
    const n = v == null || v === "" ? 0 : Number(v);
    if (!Number.isInteger(n) || n < 0 || n > 1_000_000) return fail("invalid-argument", `${name} must be a build number.`);
    return n;
  };
  const minBuild = build(d.minBuild, "Minimum build");
  const latestBuild = build(d.latestBuild, "Latest build");
  if (minBuild > latestBuild && latestBuild !== 0) {
    return fail("invalid-argument", "The minimum build can't be newer than the latest build.");
  }
  const updateUrl = str(d.updateUrl, 300);
  if (updateUrl && !updateUrl.startsWith("https://")) return fail("invalid-argument", "The update link must start with https://");
  const config = {
    minBuild,
    latestBuild,
    message: str(d.message, 200),
    updateUrl,
    announcement: str(d.announcement, 140),
    premium: d.premium === true,
    dailyPush: d.dailyPush !== false,
    enforceAppCheck: d.enforceAppCheck === true,
  };
  await deps.db.doc("config/app").set(config);
  await log(deps, adminUid, "config", config);
  return { ok: true, config };
}

// ---------- notifications ----------

export const TOPIC_ALL = "all";
export const TOPIC_DAILY = "daily";

/** Announcements are not sent to everyone between 9 PM and 7 AM in India. */
export function quietHours(nowMs: number): boolean {
  const h = istHour(nowMs);
  return h >= 21 || h < 7;
}

const androidNews = (tag: string) => ({
  collapseKey: tag,
  notification: { tag, channelId: "news", icon: "ic_stat_chittilata", color: "#FFB627" },
});

/**
 * Sends a notification to everyone who has notifications on (`{ title,
 * body }`) or to one player (`uid`). `dryRun` only reports how many phones
 * it would reach. Every send is kept in `campaigns`.
 */
export async function sendPush(deps: Deps, messaging: Messaging, adminUid: string, data: unknown) {
  const d = obj(data);
  const title = str(d.title, 60);
  const body = str(d.body, 160);
  if (!title || !body) return fail("invalid-argument", "A notification needs a title and a message.");
  const uid = str(d.uid, 128);
  const { db } = deps;
  const token = uid ? ((await db.doc(`pushTokens/${uid}`).get()).data()?.token as string | undefined) : undefined;
  const reach = uid ? (token ? 1 : 0) : (await db.collection("pushTokens").count().get()).data().count;
  if (d.dryRun === true) return { ok: true, dryRun: true, reach };
  if (uid && !token) return fail("failed-precondition", "That player has notifications off.");
  if (!uid && quietHours(deps.now()) && d.force !== true) {
    return fail("failed-precondition", "It's night in India (9 PM to 7 AM). Send anyway?");
  }
  const message = { notification: { title, body }, android: androidNews("news") };
  let sent = 0;
  let failed = 0;
  try {
    await messaging.send(token ? { ...message, token } : { ...message, topic: TOPIC_ALL });
    sent = reach;
  } catch (e) {
    failed = 1;
    const code = (e as { code?: string }).code;
    if (token && (code === "messaging/registration-token-not-registered" || code === "messaging/invalid-registration-token")) {
      await db.doc(`pushTokens/${uid}`).delete();
    }
  }
  await db.collection("campaigns").add({
    title,
    body,
    audience: uid ? { type: "user", uid } : { type: "all" },
    by: adminUid,
    at: Timestamp.fromMillis(deps.now()),
    reach,
    status: failed ? "failed" : "sent",
  });
  if (failed) return fail("failed-precondition", "The notification could not be sent. Try again.");
  return { ok: true, dryRun: false, reach: sent };
}

const REMINDERS = [
  ["🔥 Your daily chit is waiting", "Open it to keep your streak going, then guess today's movie."],
  ["🧩 Today's Daily Chit is ready", "One movie, six lives. Can you guess it?"],
  ["🎬 A new movie is hiding in today's chit", "Guess it and collect your daily XP."],
  ["👑 Don't break your streak!", "Today's chit and three new missions are waiting."],
];

/** The evening reminder for people who left daily reminders on. */
export async function dailyReminder(db: Firestore, messaging: Messaging, nowMs: number) {
  const config = (await db.doc("config/app").get()).data();
  if (config?.dailyPush === false) return { sent: false };
  const [title, body] = REMINDERS[Math.floor(nowMs / 86_400_000) % REMINDERS.length];
  await messaging.send({
    topic: TOPIC_DAILY,
    notification: { title, body },
    android: { ...androidNews("daily"), ttl: 6 * 3600 * 1000 },
  });
  return { sent: true };
}
