#!/usr/bin/env node
/**
 * Makes a Google account an admin of the ChitPlay owner console (or removes
 * it), by setting the `admin` custom claim on the Firebase Auth user.
 *
 *   node scripts/set-admin.mjs you@example.com            grant
 *   node scripts/set-admin.mjs you@example.com --revoke   remove
 *   node scripts/set-admin.mjs --uid <playerId>           by player ID
 *
 * Needs credentials for the Firebase project:
 *   gcloud auth application-default login
 * The account must have signed in to the app with Google at least once.
 * In the app: Settings → tap the version line 7 times → Check again.
 *
 * Without this script: add an empty document at `admins/<playerId>` in the
 * Firebase console (Firestore). The player ID is shown on the console's
 * "not an admin" page and in Settings → About.
 */
import { applicationDefault, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";

const args = process.argv.slice(2);
const revoke = args.includes("--revoke");
const uidAt = args.indexOf("--uid");
const uid = uidAt >= 0 ? args[uidAt + 1] : null;
const email = args.find((a, i) => !a.startsWith("--") && (uidAt < 0 || i !== uidAt + 1));
if (!uid && !email) {
  console.error("Usage: node scripts/set-admin.mjs <email> [--revoke]   or   --uid <playerId> [--revoke]");
  process.exit(1);
}

initializeApp({ credential: applicationDefault(), projectId: process.env.GCLOUD_PROJECT ?? "chittilata-game" });
const auth = getAuth();
let user;
try {
  user = uid ? await auth.getUser(uid) : await auth.getUserByEmail(email);
} catch (e) {
  if (e.code !== "auth/user-not-found") throw e;
  console.error(
    `No ChitPlay account for ${uid ?? email} yet. Sign in to the app with that Google account once ` +
      "(Profile → Sign in with Google), then run this again.",
  );
  process.exit(2);
}
const claims = { ...(user.customClaims ?? {}) };
if (revoke) delete claims.admin;
else claims.admin = true;
await auth.setCustomUserClaims(user.uid, claims);
// A removed admin's open sessions stop working straight away.
if (revoke) await auth.revokeRefreshTokens(user.uid);
console.log(`${revoke ? "Removed admin from" : "Made admin:"} ${user.email ?? user.uid} (${user.uid})`);
