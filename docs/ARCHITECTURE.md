# Chittilata architecture

## Overview

```
Android app (Flutter)                Firebase project: chittilata-game (asia-south1)
┌──────────────────────────┐         ┌──────────────────────────────────────────────┐
│ UI screens & widgets      │ reads   │ Cloud Firestore                               │
│ RoomController            │◀────────│  rooms/{id}            public room state      │
│  (streams, timers,        │         │  rooms/{id}/rounds/*   public round state     │
│   presence, claims)       │         │  rooms/{id}/hands/{uid} PRIVATE hand+character│
│ FirebaseGameRepository    │ writes  │  rooms/{id}/presence/* heartbeat (client)     │
│                           │────────▶│  rooms/{id}/audit/*    server-only log        │
│                           │ calls   │  roomCodes/{code}      server-only index      │
│                           │────────▶│ Cloud Functions (callables, Node 22, TS)      │
└──────────────────────────┘         │  game engine (pure TS, unit-tested)           │
                                      └──────────────────────────────────────────────┘
```

**The server is the only authority.** Clients never write game state. Every action (create, join, ready, settings, start, pass, timeout, reveal, next round, play again, leave) is an authenticated callable Cloud Function. Each one runs inside a Firestore **transaction**, validates the request against the authoritative state, and writes the result. Clients only *read* what they are entitled to, plus write their own presence heartbeat and their own quick-chat message.

## Code layout

| Path | Responsibility |
|---|---|
| `functions/src/engine/` | Pure game rules: catalogue, deal, exchange, characters, scoring, settings. No Firebase. |
| `functions/src/game/ops.ts` | Firestore transactions that apply the engine (one function per callable). |
| `functions/src/index.ts` | Callable wrappers, error mapping, `serverNow`, scheduled room expiry. |
| `firestore.rules` | Least-privilege read rules; all game writes denied to clients. |
| `lib/data/` | Firestore document models and `GameRepository` (Firebase and fake implementations). |
| `lib/game/room_controller.dart` | Live subscriptions, server-aligned clock, late-player state (buzz, nudge, play for), reveal claims, quick chat, feedback triggers. |
| `lib/ui/` | Screens, design-system widgets, rules content. |
| `lib/core/` | Theme tokens, preferences, sound/haptics, the daily streak/missions/puzzle, Premium. |
| `functions/src/game/admin.ts` | Owner console operations, daily totals, the evening reminder. |
| `lib/data/admin.dart`, `lib/ui/screens/admin_screen.dart` | The owner console in the app. |
| `functions/scripts/bots.mjs` | Bot players for end-to-end testing against the real backend. |
| `tool/` | Sound synthesis and brand-asset sources. |

## Data model and privacy

| Document | Who can read | Contents |
|---|---|---|
| `rooms/{id}` | members (`memberUids`) | code, host, status, players, settings, totals, final standings |
| `rounds/{key}` | members | order, current/next player, turn id, server deadlines, movie names, hand **sizes**, winner; **hands, characters and scores appear only after reveal** |
| `hands/{uid}` | **that player only** | their cards (with stable random card ids), incoming card id, secret character |
| `presence/{uid}` | members | `lastSeen` (must equal server time), `state` |
| `secrets/{key}` | nobody (server only) | each player's not-yet-picked slips, chit→card bindings, sealed character chits |
| `audit/*`, `roomCodes/*` | nobody (server only) | debug log with card details; code → room index |
| `charades/{key}` | members and spectators | Dumb Charades round: actor, six choices, guesses; the answer and scores only after the reveal |
| `cards/{uid}` | **that player only** | the Charades actor's secret movie |
| `groups/{id}`, `groups/{id}/seasons/{YYYY-MM}` | group members | friend group (name, code, members) and each month's points/games/titles; written by the server |
| `groupCodes/*` | nobody (server only) | group code → group index |
| `pushTokens/{uid}` | nobody (owner may write/delete) | this phone's FCM token |
| `config/app` | everyone | `minBuild` / `latestBuild` for update prompts, `announcement`, `premium`, `dailyPush`; written by `adminSetConfig` |
| `entitlements/{uid}` | that player, admins | Premium: `premium`, `until`, `source`; server-written |
| `feedback/{id}` | admins (create-only for players) | what a player sent from Settings |
| `reports/{id}` | admins (create-only for players) | chat reports |
| `metrics/{YYYY-MM-DD}` | admins | anonymous daily totals: `active`, `rooms`, `games`, `players`, `builds.{n}` |
| `campaigns/*`, `adminLog/*` | admins | notifications sent and admin actions; server-written |
| `admins/{uid}` | that player | who is an admin (with the `admin` sign-in claim); never client-writable |

**Spectators** (people who joined after the start, in `spectatorUids`) can read the room, rounds, presence and chat, never hands, roles or cards. **Bots** have server-made uids starting with `bot_`; their moves go through the same "play for" operations (allowed `BOT_THINK_MS` after a move opens) and are driven by the people's phones. **Push notifications** are sent by Firestore triggers only to players whose app isn't showing the game (no fresh foreground heartbeat). **Public quick-match** rooms (`public: true`) start when everyone is ready or after a countdown, with bots filling seats.

Because card ids are random per round and never appear in public documents, watching the public round state reveals nothing about which slip moved.

## Integrity mechanisms

- **Turn ids.** Every pass carries the `turnId` it was made for. A stale or competing request fails the check, so two simultaneous passes cannot both apply.
- **Idempotency keys.** Every pass carries a `requestId`. If a retried request arrives after it already succeeded, it returns `duplicate: true` and changes nothing.
- **Transactions.** Room, round and both affected hands are read and written atomically, so concurrent requests serialize.
- **Exactly-once scoring.** Movie-win points are added in the same transaction as the `exchange → characters` status change, and character points with the `characters → revealed` change. Retries can't award points twice. Round scores are stored per round (`rounds/*.scores`), separately from cumulative `totals`.
- **Picking chits: 60 s, then random.** `pickDeadline`, `charPickDeadline` (and the King & Queen `pickDeadline`) are 60 s after picking opens. After that (plus 1 s grace) any member may call `autoPickChits` / `autoPickCharacters` / `kqAutoPick` (`picksDue`), and the app does so by itself, so picking never stalls a round.
- **Turns: server deadlines, never auto-played.** `turnDeadline` and `introEndsAt` are server timestamps. A late player can still make their own move after the deadline. Nobody's pass or guess is ever made automatically: another member may call `claimTimeout` (or `kqClaimTimeout`) only when `requirePlayFor` allows it, which is 45 s after the deadline (`PLAY_FOR_AFTER_MS`), or sooner if every late player's `presence.lastSeen` is older than 45 s (`OFFLINE_AFTER_MS`). The app shows that as a **Play for …** button; until then it buzzes the late player and offers **Nudge**. Clients align their countdown using `serverNow`, which every callable response includes.
- **Deal validation.** `validateDeal` re-checks every opening deal (counts, uniqueness, diversity, no 3-of-a-kind) before a round starts.
- **Fair randomness.** Shuffles, deals, circle order, names and characters use Node's `crypto.randomInt` with Fisher–Yates.

## Picking folded chits

A round starts in `picking`. `startRoundTx` deals fair hands with `dealHands` (unchanged rules) and stores each player's hand, shuffled, in `secrets/{key}.deal`. The public round only gets `chits` (4N opaque ids), `picks` (chit → uid), `pickOpensAt` (now + 4 s, the length of the create/fold/shuffle/scatter animation) and `pickDeadline` (+25 s). Hands start empty.

- `pickChit` (transaction): the caller must be in the round, picking must be open, the chit must exist and be free, and the caller must hold fewer than 4. The chit is bound to the next slip of **the caller's own dealt hand**, so the fair-deal guarantees always hold no matter what is picked. A retry of the same chit by the same player returns the same slip (`duplicate: true`). A chit already taken fails with `already-exists`.
- `autoPickChits` (any member, after deadline + grace) fills the remaining slots with random free chits.
- When all 4N chits are picked, the round moves to `exchange`, with `introEndsAt` = now + 5 s.

**Character chits.** When someone wins, the server takes the first N−1 configured characters, shuffles them, seals one into each chit (`secrets.characters`) and publishes only `charChits`, `charPickOpensAt` (now + 4 s) and `charPickDeadline` (+20 s). `pickCharacter` lets each non-winner take exactly one chit, and the character inside is what they get. `autoPickCharacters` finishes after the deadline. `revealAt` is set only when every character is picked, and `revealRound` refuses before that.

Chit positions on the mat come from a seeded layout (`chitLayout(roundKey)`), so every phone shows the same table. During the client-side ceremony all chits collapse into one pile before scattering, so nobody can track a chit from its slip.

## Tie-breaker

When the last round is revealed, `titleTie` checks the final standings. If players share **King** (or, failing that, **Queen**) and none of them has left, the room moves to `tiebreakVote`, with `room.tiebreak = {title, uids, votes, deadline, stage: "vote"}`.

- `tiebreakVote` (tied players only): any "no" means `finished` with shared titles (`stage: "declined"`). When everyone has said "yes", a round with `tiebreak: true` is dealt to the tied players only (2-player deals are 2+2), all in the same transaction.
- `resolveTiebreakVote` (any member, after the deadline): silence counts as "no".
- During a tie-breaker round, win and character points are **not** added to `totals`/`movieWins`. On reveal they are stored as `room.tiebreakScores`, and the ranking uses them as the third key (after total and movie wins). Then `stage` becomes `"done"`.
- If a tied player leaves during the vote or the round, `stage` becomes `"cancelled"` and the titles stay shared.

## King & Queen mode

Rooms carry `mode: "movie" | "kingQueen"` (missing means movie, for older rooms) and `kqSettings` (rounds, turnSeconds, role catalogue). Rules and the state model are in [KING_QUEEN_RULES.md](KING_QUEEN_RULES.md). The pure engine is `functions/src/engine/kingqueen.ts` and the transactions are in `functions/src/game/kq.ts`.

| Document | Who can read | Contents |
|---|---|---|
| `rooms/{id}/kqRounds/{key}` | members | players, chain names/points, chit ids, picks, step, guesser, locked (uid → final role), excluded, turnId, deadlines, guess history; `revealedRoles` + `scores` **only after the round ends** |
| `rooms/{id}/kqRoles/{uid}` | **that player only** | their current role (updated privately when a wrong guess swaps it) |
| `rooms/{id}/secrets/{key}` | nobody | sealed chit → role map and the authoritative uid → role map |

- `kqPickChit` / `kqAutoPick`: one chit per player, one player per chit, transactional and idempotent. When the last chit is taken, the King is announced and `guessing` starts (`guessOpensAt` = now + 4 s).
- `kqGuess`: only the current guesser, with the current `turnId`, before the deadline, at a current candidate. `requestId` replay protection. Applies the engine transition, including forced resolutions, writes only the changed players' `kqRoles`, and when the round ends reveals roles and scores exactly once (guarded by the status change), adding totals and `kingWins`.
- `kqClaimTimeout`: any member, once `requirePlayFor` allows it (45 s over, or the guesser is offline). The server makes a uniformly random guess for the guesser.
- Leaving mid-round voids it. Fewer than 4 players ends the game. Final ranking uses `kingWins` as the second key, and there is no tie-breaker round.
- Movie Chits code paths are unchanged. `createRoom` defaults to `movie`, and King & Queen callables refuse non-King & Queen rooms.

**Capacity.** All callables run with `cpu: "gcf_gen1"` (fractional vCPU at 256 MiB) and `maxInstances: 5`, which keeps the project inside the regional Cloud Run CPU quota.

## Late players and reveal policy

Clients run a 250 ms ticker for the UI. Past a deadline, the late player's phone buzzes (again every 10 s) and shows a shaking banner; everyone else sees who they're waiting for, a **Nudge 👋** button and, once the server would allow it, **Play for …**. No pass or guess is claimed automatically. Picks are: once a pick deadline is 1.5 s past, the members' phones take turns calling the auto-pick callable. The character reveal is still claimed by clients after `revealAt` (it moves nobody's piece), and the host can also reveal early.

## Quick chat

`rooms/{id}/chat/{uid}` holds each member's latest message: `{id, kind: emoji|phrase|nudge|text, code, to, at, text?}`, and `rooms/{id}/messages/{id}` the history (written in the same batch). Members write only their own doc, `code` must be a preset code, `text` (kind `text` only) is 1–80 characters and only from a seated player at a non-public table, `to` must be a member, `at` must be server time, and rules allow one write per second. Text is masked for abusive words by `maskChatText` on the sender's and every receiver's phone. Players can mute others (device-local) or file a report: `reports/{id}` `{reporter, roomId, target, targetName, messageId, text, reason, at}` is create-only for someone in that room and unreadable from the app; review reports in the Firebase console. Codes map to emojis and Telugu/English phrases in `lib/data/chat.dart`; unknown codes from newer apps are ignored. Docs are deleted with the room.

## The daily habit

Everything daily is computed on the phone from the date (`lib/core/services/daily.dart`), so it works offline and costs the server nothing.

- **Streak and daily chit.** `dailyLast` and `dailyStreak` in preferences. Opening today's chit adds XP through `PlayerStats.record('daily:<day>', …)`, the same once-per-key path game XP uses, so a chit can't be counted twice, even across phones. The streak is 0 again once a whole day was missed. With Google sign-in it is stored as `users/{uid}.daily = {last, streak}`; on merge, the copy that opened a chit most recently wins, and `bestStreak` is an ordinary max-merged counter.
- **Missions.** Three a day, chosen from the date. Progress is today's stat counters minus a snapshot taken the first time the day is looked at.
- **Daily Chit puzzle.** `dailyMovie(day, list)` picks from `lib/data/daily_movies.dart` (a copy of the server catalogue) with a small deterministic shuffle, so everyone with the same movie list gets the same movie and no title repeats until the list is used up. The movie is pinned for the day on first view.
- **Reminder.** Phones with notifications on follow the FCM topics `all` and (unless switched off) `daily`. The scheduled function `dailyReminder` sends one message to `daily` at 7:30 PM India time unless `config/app.dailyPush` is false.

## Premium

`entitlements/{uid}` is the source of truth and only the server writes it (`adminSetPremium` today; Google Play purchase verification would write the same document later). The app listens to its own document (`Premium` in `lib/core/services/premium.dart`) and caches the answer for offline use. What it unlocks today is local and cosmetic (double daily XP, a streak shield, a crown), so there is nothing to cheat by faking it. The Premium page is hidden from players without Premium until `config/app.premium` is true.

## Owner console

See [ADMIN.md](ADMIN.md). An admin is a signed-in Google player with the `admin` custom claim or a document at `admins/{uid}`. `firestore.rules` (`isAdmin()`) lets an admin read reports, feedback, metrics, campaigns, the admin log, profiles and entitlements, and mark reports and feedback as handled. Everything else goes through admin-checked callables in `functions/src/game/admin.ts`: `adminOverview`, `adminFindPlayer`, `adminRecentPlayers`, `adminSetPremium`, `adminSetConfig`, `adminSendPush`. An admin has no extra access to rooms, hands or roles.

Anonymous daily totals live in `metrics/{day}` (India time): `checkIn` (called by each phone at most once a day) adds to `active` and `builds.{n}`, `createRoom` adds to `rooms`, and a room reaching `finished` adds to `games` and `players`. No user or device ID is stored.

## App Check

`main.dart` activates Firebase App Check with the Play Integrity provider (debug provider in debug builds, skipped against the emulators). Callable functions verify the token on every call; `functions/src/game/appcheck.ts` decides whether a call without a valid token is refused, from `config/app.enforceAppCheck`, read at most once a minute per function instance. A failed read keeps the last answer, so a Firestore hiccup never locks players out. Owner-console callables skip the check. `checkIn` counts opens that came with a valid token (`metrics/{day}.verified`), which is how the owner knows when enforcing is safe.

## Reliability

- Anonymous Firebase Auth keeps a stable uid per install, so reopening the app resumes the same seat. The last room id is stored locally and reopened on launch.
- Firestore snapshots of metadata drive the "Reconnecting…" banner. Presence heartbeats every 20 s mark players online, away (backgrounded) or offline.
- `hand.roundKey` must match the round on screen, so a stale hand is never shown.
- A scheduled function closes rooms idle for 24 h and frees their codes.

## Crash reporting

`main.dart` routes Flutter framework errors and uncaught async errors to Crashlytics. Collection is on in release builds only. `firebase-crashlytics-ndk` captures native crashes. R8 mapping files and native symbols upload automatically on release builds. Dart symbols from `--obfuscate --split-debug-info` are uploaded with `firebase crashlytics:symbols:upload`. No player names, card names or room codes are attached to reports.

## Decisions worth knowing

- **Sequential passing:** passing goes one player at a time, as the brief describes, so the starter briefly holds 3 slips.
- **Win check:** both the passer's and the receiver's hands are checked after every pass. If both complete at once, the passer wins.
- **Leaving mid-round voids the round,** because the leaver's slips can't keep circulating. Disconnecting does not count as leaving.
- **No external movie API.** No legitimate one was configured, so the catalogue in `functions/src/engine/catalogue.ts` is the source of truth. The `familiar` flag is an editorial "well-known" marker, not a popularity ranking.
