import type { Firestore } from "firebase-admin/firestore";

/**
 * App Check (Play Integrity) tells the server a request comes from the real
 * app installed from Google Play, on a device that passes Google's checks.
 *
 * Tokens are verified on every callable, but only *required* when
 * `config/app.enforceAppCheck` is true, so the switch can be flipped from the
 * owner console once almost every phone runs a build that sends tokens
 * (2.10.0, build 15, or newer). Until then requests without a token are let
 * through, exactly as before. Owner-console callables are never blocked, so
 * an admin can always switch enforcement off again.
 */
export const APP_CHECK_MESSAGE = "Please update ChitPlay from Google Play to keep playing.";

/** How long one function instance trusts its last read of the switch. */
export const ENFORCE_CACHE_MS = 60_000;

/**
 * Returns a function that says whether tokens are required right now. The
 * answer is cached per instance; when the setting can't be read, the last
 * known answer stands (and before any read: not required).
 */
export function enforcementReader(load: () => Promise<boolean>, now: () => number = Date.now, ttlMs = ENFORCE_CACHE_MS) {
  let value = false;
  let readAt = Number.NEGATIVE_INFINITY;
  return async (): Promise<boolean> => {
    if (now() - readAt < ttlMs) return value;
    try {
      value = await load();
    } catch {
      // Keep the last answer: a failed read must not lock anyone out.
    }
    readAt = now();
    return value;
  };
}

/** Reads the switch from `config/app`. */
export const loadEnforcement = (db: Firestore) => async () => (await db.doc("config/app").get()).data()?.enforceAppCheck === true;

/** Whether a request may proceed. */
export function allowed(hasToken: boolean, required: boolean): boolean {
  return hasToken || !required;
}
