import { initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { setGlobalOptions } from "firebase-functions/v2";
import { CallableRequest, HttpsError, onCall } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/v2";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { getAuth } from "firebase-admin/auth";
import * as account from "./game/account";
import * as admin from "./game/admin";
import * as appCheck from "./game/appcheck";
import * as push from "./game/push";
import * as groups from "./game/groups";
import * as publicTables from "./game/public";
import * as charadesOps from "./game/charades";
import type { RoomDoc, RoundDoc } from "./game/model";
import type { KqRoundDoc } from "./game/kq";
import { GameError, secureRng } from "./engine";
import * as ops from "./game/ops";
import * as kq from "./game/kq";
import { ROOM_TTL_HOURS } from "./game/model";

initializeApp();
// Small, short transactions: a fractional CPU and few instances keep the
// project well inside its regional Cloud Run CPU quota.
setGlobalOptions({ region: "asia-south1", maxInstances: 5, memory: "256MiB", cpu: "gcf_gen1" });

const deps = (): ops.Deps => ({ db: getFirestore(), now: Date.now, rng: secureRng });

type Op = (deps: ops.Deps, uid: string, data: unknown, verified: boolean) => Promise<object>;

/** Whether App Check tokens are required (the owner console's switch). */
const appCheckRequired = appCheck.enforcementReader(() => appCheck.loadEnforcement(getFirestore())());

/**
 * Wraps a game operation as an authenticated callable. Every response carries
 * `serverNow` so clients can align their countdowns to server deadlines.
 * Logs never include card names or hands.
 */
function callable(name: string, op: Op) {
  return onCall({ cors: false }, async (req: CallableRequest) => {
    const uid = req.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
    // `req.app` is set only when a valid App Check token came with the call.
    if (!appCheck.allowed(!!req.app, await appCheckRequired())) {
      throw new HttpsError("failed-precondition", appCheck.APP_CHECK_MESSAGE);
    }
    try {
      const result = await op(deps(), uid, req.data, !!req.app);
      return { ...result, serverNow: Date.now() };
    } catch (e) {
      if (e instanceof GameError) throw new HttpsError(e.code, e.message);
      if (e instanceof HttpsError) throw e;
      logger.error(`${name} failed`, { uid, error: (e as Error).message });
      throw new HttpsError("internal", "Something went wrong. Please try again.");
    }
  });
}

/** An owner-console operation: the caller must be an admin. */
function adminCallable(name: string, op: (deps: ops.Deps, uid: string, data: unknown) => Promise<object>) {
  return onCall({ cors: false }, async (req: CallableRequest) => {
    const auth = req.auth;
    if (!auth) throw new HttpsError("unauthenticated", "Sign in first.");
    try {
      const d = deps();
      await admin.requireAdmin(d.db, { uid: auth.uid, token: auth.token });
      return await op(d, auth.uid, req.data);
    } catch (e) {
      if (e instanceof GameError) throw new HttpsError(e.code, e.message);
      if (e instanceof HttpsError) throw e;
      logger.error(`${name} failed`, { uid: auth.uid, error: (e as Error).message });
      throw new HttpsError("internal", "Something went wrong. Please try again.");
    }
  });
}

/** Firebase Auth lookups for the console's player search. */
const findAuthUser: admin.FindAuthUser = async (by) => {
  try {
    const u = by.email ? await getAuth().getUserByEmail(by.email) : await getAuth().getUser(by.uid!);
    return {
      uid: u.uid,
      email: u.email ?? u.providerData.find((p) => p.email)?.email,
      displayName: u.displayName ?? u.providerData.find((p) => p.displayName)?.displayName,
      anonymous: u.providerData.length === 0,
      createdAt: u.metadata.creationTime,
      lastSignInAt: u.metadata.lastSignInTime,
    };
  } catch (e) {
    const code = (e as { code?: string }).code;
    if (code === "auth/user-not-found" || code === "auth/invalid-uid" || code === "auth/invalid-email") return null;
    throw e;
  }
};

export const adminOverview = adminCallable("adminOverview", (d) => admin.overview(d));
export const adminFindPlayer = adminCallable("adminFindPlayer", (d, _uid, data) => admin.findPlayer(d, findAuthUser, data));
export const adminRecentPlayers = adminCallable("adminRecentPlayers", (d) => admin.recentPlayers(d));
export const adminSetPremium = adminCallable("adminSetPremium", admin.setPremium);
export const adminSetConfig = adminCallable("adminSetConfig", admin.setConfig);
export const adminSendPush = adminCallable("adminSendPush", (d, uid, data) => admin.sendPush(d, getMessaging(), uid, data));
export const checkIn = callable("checkIn", admin.checkIn);

/** The evening "your daily chit is waiting" reminder (7:30 PM in India). */
export const dailyReminder = onSchedule({ schedule: "30 19 * * *", timeZone: "Asia/Kolkata" }, async () => {
  const result = await admin.dailyReminder(getFirestore(), getMessaging(), Date.now());
  logger.info("dailyReminder", result);
});

export const createRoom = callable("createRoom", async (d, uid, data) => {
  const result = await ops.createRoom(d, uid, data);
  await admin.bump(d.db, d.now(), { rooms: 1 });
  return result;
});
export const joinRoom = callable("joinRoom", ops.joinRoom);
export const setReady = callable("setReady", ops.setReady);
export const updateSettings = callable("updateSettings", ops.updateSettings);
export const kickPlayer = callable("kickPlayer", ops.kickPlayer);
export const warnPlayer = callable("warnPlayer", ops.warnPlayer);
export const respondToWarning = callable("respondToWarning", ops.respondToWarning);
export const enforceWarnings = callable("enforceWarnings", ops.enforceWarnings);
export const endGame = callable("endGame", ops.endGame);
export const takeSeat = callable("takeSeat", ops.takeSeat);
export const endExchange = callable("endExchange", ops.endExchange);
export const addBot = callable("addBot", ops.addBot);
export const claimSeat = callable("claimSeat", ops.claimSeat);
export const answerSeatClaim = callable("answerSeatClaim", ops.answerSeatClaim);
export const quickMatch = callable("quickMatch", publicTables.quickMatch);
export const charadesGuess = callable("charadesGuess", charadesOps.charadesGuess);
export const charadesReveal = callable("charadesReveal", charadesOps.charadesReveal);
export const createGroup = callable("createGroup", groups.createGroup);
export const joinGroup = callable("joinGroup", groups.joinGroup);
export const leaveGroup = callable("leaveGroup", groups.leaveGroup);
export const leaveRoom = callable("leaveRoom", ops.leaveRoom);
export const startGame = callable("startGame", ops.startGame);
export const nextRound = callable("nextRound", ops.nextRound);
export const pickChit = callable("pickChit", ops.pickChit);
export const autoPickChits = callable("autoPickChits", ops.autoPickChits);
export const pickCharacter = callable("pickCharacter", ops.pickCharacter);
export const autoPickCharacters = callable("autoPickCharacters", ops.autoPickCharacters);
export const passCard = callable("passCard", ops.passCard);
export const claimTimeout = callable("claimTimeout", ops.claimTimeout);
export const revealRound = callable("revealRound", ops.revealRound);
export const playAgain = callable("playAgain", ops.playAgain);
export const tiebreakVote = callable("tiebreakVote", ops.tiebreakVote);
export const resolveTiebreakVote = callable("resolveTiebreakVote", ops.resolveTiebreakVote);
export const kqPickChit = callable("kqPickChit", kq.kqPickChit);
export const kqAutoPick = callable("kqAutoPick", kq.kqAutoPick);
export const kqGuess = callable("kqGuess", kq.kqGuess);
export const kqClaimTimeout = callable("kqClaimTimeout", kq.kqClaimTimeout);
export const ping = callable("ping", async () => ({}));
export const deleteAccount = callable("deleteAccount", (d, uid) =>
  account.deleteAccount(d, uid, async (id) => {
    try {
      await getAuth().deleteUser(id);
    } catch (e) {
      // Already gone (a repeated request) is fine.
      if ((e as { code?: string }).code !== "auth/user-not-found") throw e;
    }
  }),
);

export const expireRooms = onSchedule({ schedule: "every 6 hours", timeZone: "Asia/Kolkata" }, async () => {
  const result = await ops.expireRooms(deps(), ROOM_TTL_HOURS * 3600 * 1000);
  logger.info("expireRooms", result);
  // Abuse reports and feedback are kept for a year (see the privacy
  // policy), then deleted.
  const db = getFirestore();
  for (const name of ["reports", "feedback"]) {
    const old = await db
      .collection(name)
      .where("at", "<", Timestamp.fromMillis(Date.now() - 365 * 24 * 3600 * 1000))
      .limit(400)
      .get();
    if (!old.empty) {
      const batch = db.batch();
      old.docs.forEach((d) => batch.delete(d.ref));
      await batch.commit();
      logger.info(`expired ${name}`, { count: old.size });
    }
  }
});

// ---------- push notifications ----------

/** Sends pushes for one change; a failed push never affects the game. */
async function notify(roomId: string, make: (room: RoomDoc) => push.Push[]) {
  try {
    const db = getFirestore();
    const room = (await db.collection("rooms").doc(roomId).get()).data() as RoomDoc | undefined;
    if (!room || room.status === "closed") return;
    const pushes = make(room).filter((p) => room.memberUids.includes(p.uid));
    await push.deliver(db, getMessaging(), roomId, pushes, Date.now());
  } catch (e) {
    logger.warn("push failed", { roomId, error: (e as Error).message });
  }
}

export const pushOnRound = onDocumentWritten("rooms/{roomId}/rounds/{key}", async (event) => {
  const after = event.data?.after.data() as RoundDoc | undefined;
  if (!after) return;
  const before = event.data?.before.data() as RoundDoc | undefined;
  await notify(event.params.roomId, (room) => push.roundPushes(before, after, push.namesOf(room)));
});

export const pushOnKqRound = onDocumentWritten("rooms/{roomId}/kqRounds/{key}", async (event) => {
  const after = event.data?.after.data() as KqRoundDoc | undefined;
  if (!after) return;
  const before = event.data?.before.data() as KqRoundDoc | undefined;
  await notify(event.params.roomId, () => push.kqPushes(before, after));
});

/** Room status changes: tie-breaker pushes, and finished games count for groups. */
export const onRoomStatus = onDocumentWritten("rooms/{roomId}", async (event) => {
  const after = event.data?.after.data() as RoomDoc | undefined;
  const before = event.data?.before.data() as RoomDoc | undefined;
  if (!after) return;
  // A warned player may well have the app closed: that is the one push
  // that matters most.
  const warned = push.warningPushes(before, after);
  if (warned.length > 0) await notify(event.params.roomId, () => warned);
  if (after.status === before?.status) return;
  if (after.status === "finished") {
    // Anonymous totals for the owner console: games finished, people in them.
    const people = after.memberUids.filter((u) => !u.startsWith("bot_")).length;
    await admin.bump(getFirestore(), Date.now(), { games: 1, players: people });
  }
  if (after.status === "finished" && after.groupId) {
    try {
      await groups.recordGroupGame(getFirestore(), event.params.roomId, after, Date.now());
    } catch (e) {
      logger.error("group season failed", { roomId: event.params.roomId, error: (e as Error).message });
    }
  }
  await notify(event.params.roomId, () => push.roomPushes(before, after));
});

export const pushOnNudge = onDocumentWritten("rooms/{roomId}/chat/{uid}", async (event) => {
  const after = event.data?.after.data() as { kind?: string; to?: string | null } | undefined;
  if (after?.kind !== "nudge") return;
  await notify(event.params.roomId, (room) => push.nudgePush(after, event.params.uid, push.namesOf(room)));
});
