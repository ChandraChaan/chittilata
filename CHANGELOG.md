# Changelog

All notable changes to Chittilata. Versions follow [Semantic Versioning](https://semver.org/).

## [2.10.0] — 2026-12-01

### Added
- **App Check with Play Integrity.** The app now proves to the server that it is the real ChitPlay installed from Google Play, on a device that passes Google's checks. Every game call carries a short-lived token, and the server verifies it.
- **"Only allow the real app" switch** in the owner console → *Settings*. Off by default. While off, calls without a token are let through, exactly as before, so older versions keep working. When on, they are refused with "Please update ChitPlay from Google Play to keep playing." It takes up to a minute to apply, and owner-console calls are never blocked, so it can always be switched off again.
- **"Verified today"** in the console's Overview, and per day in the 14-day list: how many of the phones that opened the app sent a valid token. Switch enforcement on once this is close to "Opened".

### Notes
- Debug builds use App Check's debug provider; builds run against the local emulators skip App Check.
- The bot script (`functions/scripts/bots.mjs`) sends no token, so it stops working against production while enforcement is on.
- Firestore has its own App Check enforcement switch in the Firebase console (App Check → Cloud Firestore). Leave it unenforced until "Verified" is close to "Opened" as well.

## [2.9.0] — 2026-12-01

A reason to open ChitPlay every day, an owner console, and the groundwork for Premium.

### Added
- **Daily chit and streak.** The home screen has a *Today* card: open one chit a day for free XP (10, 15, 20, 25, 30, 40, then 75 on day 7, and round again) and grow a 🔥 streak. Miss a day and it starts over. Three new badges for 3, 7 and 30 days.
- **Daily Chit puzzle.** One movie a day, the same for everyone with the same movie list: guess it letter by letter with six lives. The release year appears as a hint after three wrong guesses. Solving pays up to 60 XP, and the result can be shared without giving the movie away. A *Movie buff* badge for 10 solved.
- **Daily missions.** Three a day (the puzzle, plus two such as *Finish a game* or *Win a round*), each with XP to collect.
- **Evening reminder.** One "your daily chit is waiting" notification at 7:30 PM India time, with its own switch in Settings → *Daily chit reminder*. It follows the main Notifications switch.
- **The streak follows you.** With Google sign-in the streak is saved to the cloud profile. Guests who have a streak or a level to lose are offered sign-in on the Today screen (it can be closed for good).
- **Send feedback** in Settings → About: an idea, a problem or a thank-you, straight to the developer.
- **Announcements.** One line from the developer at the top of the home screen; closing it hides that text.
- **Owner console** (for the developer). Seven taps on the version line in Settings, then an admin Google account: today's numbers and the last 14 days, players (find by ID or email, give or remove Premium, notify one player), a notification to everyone (counted first, confirmed, refused at night in India unless forced), an inbox of chat reports and feedback, and app settings (update prompts, announcement, evening reminder, Premium page). See [docs/ADMIN.md](docs/ADMIN.md).
- **Premium groundwork.** A server-written entitlement (`entitlements/{uid}`) that today only an admin can grant. Premium doubles the daily chit's XP, adds a streak shield (one missed day forgiven per week) and shows a 👑. The Premium page stays hidden until it is switched on from the console; buying Premium is not in the app yet.
- Settings → About shows your **Player ID** (tap to copy), to quote when asking for help.
- Profile shows your best streak and Daily Chits solved.

### Changed
- `config/app` is now saved from the owner console (`adminSetConfig`) and gained `announcement`, `premium` and `dailyPush`.
- The server keeps **anonymous daily totals** (`metrics/{day}`: app opens, rooms, finished games, people in them, opens per app build). Nothing about who is stored. The app reports "opened today" at most once a day.
- Chat reports can now be read and marked handled by an admin in the console (before: only in the Firebase console). Players still can't read them.
- Deleting an account also deletes its Premium entitlement.
- Privacy policy and Data safety answers cover feedback, the daily totals, the reminder and announcement notifications, and Premium.

### Deploy notes
- Deploy **rules and functions before releasing the app**: `firebase deploy --only functions,firestore:rules`. Older app versions keep working with the new rules.
- Make yourself an admin once: `cd functions && node scripts/set-admin.mjs you@example.com` (after signing in to the app with that Google account).

## [2.8.0] — 2026-11-19

### Added
- **Optional Google sign-in.** Profile and Settings have *Sign in with Google*. Your guest player is linked to the Google account, keeping the same player ID, rooms and groups. Your name, avatar, level and XP, stats, badges and match history are then saved to a cloud profile (`users/{uid}`, readable and writable only by you). They follow you to other phones and survive reinstalls. Copies merge both ways: the larger of each counter, plus every badge and game from either copy. If that Google account already has a ChitPlay player, the app asks first, then switches to it and adds this phone's progress. *Sign out* goes back to a fresh guest. Playing without signing in works exactly as before.
- **Delete my account and data** in Settings (and on your profile when signed in). The new `deleteAccount` function takes you out of your rooms and groups, removes your name from your groups, and deletes your cloud profile, push token and sign-in. The phone's profile is cleared too. Without the app, see https://chittilata-game.web.app/delete-account.

### Changed
- Privacy policy and Data safety answers cover the optional Google sign-in (email address and name), the cloud profile and account deletion.
- Firebase: Google is enabled as a sign-in provider, and the upload key's SHA-1/SHA-256 are registered next to Play App Signing's (`google-services.json` refreshed).

## [2.7.0] — 2026-11-19

### Added
- **Invite a contact.** *Contact* in the lobby opens Android's own contact picker. ChitPlay gets only the one number you tap, and needs no contacts permission. Then send the invite on WhatsApp (straight to that chat) or by text message, with the room link typed in. The number stays on your phone: it isn't stored or sent to our server.
- **QR code invites.** *QR code* in the lobby shows a big code of the room's invite link. Friends at the same table scan it with their phone camera to join, or reach the Play Store page if they don't have ChitPlay yet.

## [2.6.0] — 2026-11-19

ChitPlay: English first, Telugu as an option.

### Changed
- **New name: ChitPlay.** The launcher label, home and splash screens, invites, invite-link pages and the store listing now say ChitPlay (formerly Chittilata). Telugu script is gone from the brand: the icon shows a crown on paper chits, face-down chits read "CHIT", and the home artwork uses an English title.
- **English movies by default.** New rooms, including quick-match tables, start with English (Hollywood) titles. Older apps get English too, since the server default changed.
- Movie lists are shown English first everywhere.

### Added
- **Pick your movies.** The first time you create a Movie Chits or Dumb Charades room, ChitPlay asks which movies your group knows: English (pre-selected), Telugu, all-Indian or mixed. Change it any time in Settings → *Movies for new games*; the host can still switch lists in the lobby. `createRoom` accepts the creator's list.
- New icon, feature graphic, invite preview and GitHub social preview (sources in `tool/brand/`), and fresh store screenshots with English movies.

## [2.5.0] — 2026-11-19

First update after the Google Play production launch: chat safety and store compliance.

### Added
- **Mute and report.** Long-press any message in the room chat (or use the chat's ⋮ menu) to mute a player on your phone, which hides their messages and nudges, or report them. A report goes to the developer for review, written to a create-only `reports` collection that nobody can read from the app, and mutes them too.
- **Typed chat switch.** Settings → *Typed chat messages* hides everything other players type; emojis and preset lines still show. Muted players can be unmuted from Settings.
- **Privacy policy and contact links** in Settings → About.

### Changed
- **Abusive words are filtered on every phone, not just the sender's,** and disguised spellings ("sh1t", "fuuuck", "f u c k") are caught too. Text sent from an old or modified app is masked when it arrives.
- **Only seated players can type messages.** People watching a game use emojis and preset lines; the security rules enforce it.
- **Crashlytics records uncaught Dart errors as non-fatal,** so crash-free numbers count real crashes only.
- Privacy policy, Data safety and listing docs now describe typed chat and reports. Reports are deleted after a year by the existing 6-hourly cleanup job.

## [2.4.0] — 2026-11-03

### Fixed
- **Character chits that would not respond after the last pick.** A slip still "unfolding" from your fourth movie pick (or a role chit from the previous King & Queen round) stayed queued when the phase changed, and the next picking screen treated it as a reveal in progress, refusing every tap. Reveals now belong to their own phase and are dropped when it ends.
- **Black screen after Return to home.** A slow leave (a cold Cloud Function) let a second tap, or a back gesture, pop the screen twice, removing the home screen too. Leaving now pops exactly once, finishes within 5 seconds even when the server is slow, and falls back to the home screen if the room was the only screen.
- **King and Queen declared before the last round was shown.** The final round's results now appear first, and everyone taps *See final results* to reach the ceremony. In King & Queen, a guess with a single candidate left is no longer made by the server: the player confirms it themselves, so a round never ends before everyone has played their step.

### Added
- **Host controls, at any time.** From the room menu (⋮) the host can end the game for everyone (the round is void, points so far decide the titles), warn a silent player, remove players during a game, or close a lobby. Players can leave from any screen.
- **"Are you still there?" warnings.** A warned player gets a loud banner and 60 seconds to tap *I'm here!* (any move counts). If they don't respond, any phone in the room has the server remove them; after two warnings the host can remove them immediately. Warnings are also pushed to a closed app.
- **Join a running game.** Someone who joins after the start can take a free seat and plays from the next round with 0 points, in every mode. The round in progress is never disturbed.
- **No more stalemates.** After 4 full laps of passing with no winner, the host can end the round: everyone picks a character chit, and one of them is a King worth the win points. A lap counter shows how long the slips have been going round.
- **Room chat.** A chat panel with the room's history, 16 emoji reactions, 20 fun preset lines (English first, Telugu classics kept) and, in rooms of friends, short typed messages (80 characters, family-safe). Quick-match tables stay preset-only. Unread messages show on the chat button.
- **ChitPlay.** Chittilata now carries ChitPlay as its global name (title bar, home, splash, invites). The app is English-first everywhere; Telugu stays as flavour.
- **Drag and drop.** Drag a folded chit down into your tray to pick it. Drag a slip onto the circle to pass it (the circle lights up with "Drop to pass to …"), or drop a slip on another to rearrange your hand; tapping and the Pass button still work.
- **A passing screen built to be stared at.** No scrolling: the circle sizes itself to the room left after the status panel and your hand. The countdown and lap count sit in the middle of the circle, every pass sends a folded slip visibly flying along the arrow to the next seat, the current player's seat glows, every seat shows its running score, the movie chips show how many of each you hold (green when you're one away), and the hand header says what you're collecting ("Collecting Simha · 2 of 4"). The host's End-round control appears in the status panel when a stalemate is allowed.
- **Polish.** Scores count up instead of jumping, "your turn" glows, the warning and stalemate banners animate in, and the final screen explains an early end.

### Changed
- Removed players see why (host removal vs. no response); people removed for not responding may rejoin.
- The leave dialog explains that leaving is allowed at any time, and says when leaving won't disturb a round.

## [2.3.1] — 2026-11-03

### Fixed
- **The last chits not responding.** After every pick, a full-screen "You picked…" reveal covered the mat for about two seconds, and a tap during it only skipped the reveal. The slip now unfolds in a small card above your tray that taps go straight through, so quick picks always land. The "Time's up!" banner also lets taps through.

### Changed
- **Picking chits has a 1-minute timer, then picks for you.** Movie chits, character chits and King & Queen role chits: when the minute is up, anything not yet picked is picked at random, so a round never waits on someone who walked away. The last 5 seconds tick and the screen says "picked for you in Ns". (Passing and guessing still never play for you automatically; others can still nudge or "Play for" a late player.)

## [2.3.0] — 2026-11-02

### Added
- **🎭 Movie Dumb Charades**, a third game mode for people playing together: one player secretly gets a movie and acts it out, everyone else picks it from six titles. Fastest right guess scores most; the actor scores too.
- **🤖 Practice with bots** in Movie Chits and King & Queen, and an *Add a bot* button for hosts. Bots think for a moment, then pick, pass and guess on their own.
- **🌐 Play online (quick match).** Get matched into a public table with other players; it starts when everyone is ready or after 40 seconds, and bots fill empty seats. Names with abusive words are hidden from strangers.
- **📨 Invite links.** *Invite friends* shares a link (WhatsApp, any app) that opens the app straight into the room, or the Play Store page if it isn't installed. Group invites work the same way.
- **🔔 Notifications.** "Your turn", new rounds, nudges and tie-breaker votes reach you when the app is closed. Never when you're looking at the game. Switch them off in Settings.
- **👀 Watch and rejoin.** Joining a game that already started lets you watch (and send emojis). After reinstalling or changing phones, tap *I am …* on your old seat; once the host approves, you continue with your score from the next round. Watchers get seats when the game is played again.
- **😀 Profiles.** Pick an avatar emoji everyone sees, earn XP and levels, track your stats, and unlock 14 badges.
- **👥 Friend groups.** Save your regular circle, play games that count for the group, and climb a monthly leaderboard with a champion each month.
- **🪔 Festival themes** for Sankranti, Ugadi and Diwali (kites, mango-leaf toranam, glowing diyas), automatic around each festival or picked in Settings.

### Changed
- Home has a profile chip, groups, Play online and a third game.
- Lobbies show the group a game counts for, quick-match countdowns, and bots.

## [2.2.0] — 2026-11-02

### Added
- **New sound design.** Every sound is newly made for the app: a crisp 3D-button click, softer taps and back clicks, whooshes when sheets and dialogs open, a battle-start "boom" when the game begins, chimes when friends join, chat pops, a knock-knock nudge, urgent ticks in the last 3 seconds, coin sounds and a bigger victory fanfare.
- **Music.** A festive menu theme (tabla, bansuri-style flute, santoor sparkle) and a lighter in-game groove, crossfading between menus and games. On by default; turn it off in Settings. It pauses when the app goes to the background and plays alongside other apps' audio instead of stopping it.
- **Haptics.** Patterns for game start, your turn, wins (a rising roll), and "not allowed" (double thump), on top of the existing taps and buzzes.
- **Update checks.** If `config/app` in Firestore sets `minBuild` above the installed build, the app shows a full-screen "Update required" page; `latestBuild` shows a dismissible "New version available" card. Update uses Google Play's in-app update, or opens the store (or `updateUrl`).
- Layout tests: every screen is rendered on a small phone, a 16:9 phone, a tablet and at 130%, 160% and 200% text size, and must not overflow.

### Changed
- **New look.** Deeper night-sky background with soft glows and stars; chunky gold 3D buttons that sink when pressed; glassy panels; gold logo title; gold-edged dialogs and sheets.
- Tapping a button that isn't available yet (e.g. Start before everyone is ready) gives a soft "not yet" buzz instead of nothing. Errors from the server do too.
- On tablets and foldables, screens stay a comfortable width in the middle instead of stretching edge to edge.

### Fixed
- Text and buttons that ran off the screen with large system fonts or on small phones: the round-results rows, tie-breaker rows, the round intro, the late-player banner, the lobby header, the how-to-play pages and the name strip on the slip table.

## [2.1.1] — 2026-11-02

### Fixed
- **Top crash in 2.0.0** (549 crash reports from 9 players): "The error handler of Future.catchError must return a value of the future's type". Fire-and-forget server calls such as reveal, timeouts and tie-breaker votes returned the callable's `Future<Map>` from `Future<void>` methods, so whenever one failed (for example, two phones racing to reveal) the error handler itself threw, again and again. They now return a real `Future<void>`, and a test guards it.
- A crash when tapping **Next** in the how-to-play pages on phones with animations turned off.
- **The last chits jumped away from your finger.** When the pick timer ran out, the "Time's up!" banner took space at the bottom, the mat shrank and every chit moved up, so taps on the last 2–3 chits landed on empty mat. The banner (and the offline banner) now float over the top of the screen, so the mat and your hand never move.

### Added
- Settings → About shows the installed app version, so you can check which build a phone has.

## [2.1.0] — 2026-11-01

### Added
- **💬 Quick chat**: one-tap emojis and preset phrases in Telugu and English (త్వరగా! ⏰, అయ్యో! 😩, Good game! 🤝…) float up on everyone's screen, in the lobby and during play. Presets only: no free text to moderate.
- **👋 Nudge**: buzz a slow player's phone. Nudges aimed at you show big and vibrate.
- Late-player banner: "Waiting for Ravi ⏰" → "Ravi is thinking hard 🤔" → "Ravi fell asleep 😴", or "offline 📵".
- Debug and profile builds can play against local Firebase emulators (`--dart-define=USE_EMULATOR=true`); bots can chat and nudge (`--chat`).
- MIT license.
- README with demo GIF, screenshot gallery and architecture diagram; social preview image.
- `SECURITY.md` (private vulnerability reporting), `CONTRIBUTING.md`, issue and pull request templates, Dependabot configuration.

### Changed
- **Nothing is played automatically when time runs out**: no auto-pass, auto-pick or auto-guess. The late player's phone buzzes (and again every 10 s) with a shaking "Time's up!" banner, and they can still play. Another player can **Play for** them only 45 s after the deadline, or straight away if their phone is offline; the server enforces both.
- CI runs with a read-only token. The release workflow now correctly detects the optional Firebase service account and deletes it after use.
- Stopped tracking the downloaded Crashlytics symbol tool (`.crashlytics/`).

### Fixed
- Folded chits that didn't respond to taps, especially the last few on the mat: tilted corners were outside the tap area, a neighbour's invisible margin could take the tap, chits near the edge poked off the table, and the 25 s pick timer could auto-pick the chits you were reaching for. Taps now pick the chit drawn under your finger, or the nearest one within reach.

## [2.0.0] — 2026-10-30

### Added
- **👑 King & Queen**, a second game mode for 4–10 players, with its own lobby, settings, rules and screens:
  - Role names are written, folded, shuffled and scattered. Each player picks exactly one chit, which unfolds privately.
  - The King hunts the Queen, the Queen the next role, and so on down the chain. Wrong guesses swap roles and lose the turn. Forced resolution when only one candidate remains. Random server guesses on timeout.
  - Final-role scoring, cumulative leaderboard, rounds-as-King tie-break, round-by-round table.
  - Host settings: rounds (1–30), time per guess, points for every role, names for optional roles.
- Written rules specification and state model (`docs/KING_QUEEN_RULES.md`), a pure engine with property tests (1,050 random rounds), emulator transaction tests and privacy rule tests.
- Home screen with a mode chooser; Join with a code moved above the fold; per-mode how-to-play.
- King & Queen bots (`--mode kq`).

### Changed
- Cloud Functions now use a fractional CPU and at most 5 instances each, to stay within the regional Cloud Run CPU quota.
- Version 2.0.0 (build 3).

### Unchanged
- Movie Chits rules, dealing, picking, scoring, tie-breakers and security rules. All Movie Chits tests still pass.

## [1.0.0] — 2026-10-30

The first stable release of **Movie Chits**, the Telugu paper-slip game *Chittilu Aata*.

### Added
- **Folded-chit picking.** Movie names are written, folded, shuffled and scattered on a woven mat. Each player picks 4 chits that unfold privately, with sound and haptics. Server-authoritative: a chit can be taken once, players are capped at 4, retries are idempotent, and the deadline auto-picks.
- **Character chits.** Non-winners each pick one sealed character chit (Queen, Police, Thief…) and reveal it privately.
- Paper fold, shuffle, pick and unfold sound effects.
- Bot players (`functions/scripts/bots.mjs`) can pick chits, use `--pick-delay`, and claim deadlines like the app.
- Updated how-to-play video showing chit picking.

### Changed
- Rounds now start in a `picking` phase. The fair-deal rules, passing, scoring and tie-breakers are unchanged.
- A new server-only `rooms/{id}/secrets` document, denied to all clients by the security rules.

### Notes
- Requires the backend deployed with this version. `v1.0.0-beta.1` clients do not understand the picking phase.

## [1.0.0-beta.1] — 2026-10-30

First beta: rooms for 3–10 players, fair server-side dealing, timed passing, four-of-a-kind wins, secret characters, reveals, King & Queen ceremony with an optional tie-breaker round, match history, sound, music and vibration settings, and Crashlytics.
