# Owner console

A screen inside the app for the developer: how many people play, who they are, a way to reach them, what they report, and the app's remote settings. It is modelled on the console in the Devalay app.

## Opening it

1. **Settings → About**, tap the **Version** line seven times.
2. Sign in with Google if you haven't (the same optional sign-in every player has).
3. If the account is an admin, the console opens. Otherwise it shows "This account is not an admin" and the account's **Player ID**.

Hiding the entry point is only a convenience. What keeps everyone else out is on the server: `firestore.rules` and every admin function check the caller.

## Who is an admin

Either of these, and nothing else:

- the **`admin` custom claim** on the Firebase Auth user, or
- a document at **`admins/{playerId}`** in Firestore (any content, even empty).

Neither can be written from the app.

**Grant with the script** (needs `gcloud auth application-default login` once, with an account that can manage the Firebase project):

```bash
cd functions
node scripts/set-admin.mjs you@example.com            # grant
node scripts/set-admin.mjs you@example.com --revoke   # remove (signs their sessions out)
node scripts/set-admin.mjs --uid <playerId>           # by player ID
```

The account must have signed in to the app with Google once. Then tap **Check again** in the app.

**Grant by hand:** Firebase console → Firestore → collection `admins` → add a document whose ID is the Player ID. Delete it to remove access.

## What it does

| Tab | What you see and do | Behind it |
|---|---|---|
| **Overview** | Opened today, games today, rooms playing and in lobbies, signed-in players, phones with notifications on, friend groups, Premium players, open reports, new feedback, and the last 14 days | `adminOverview` (counts and `metrics/{day}`) |
| **Players** | Recently active signed-in players; find anyone by Player ID or Google email. For a player: give Premium for 30 days, a year or with no end date, remove it, or send them a notification | `adminRecentPlayers`, `adminFindPlayer`, `adminSetPremium`, `adminSendPush` |
| **Send** | A notification to every phone with notifications on. It counts the phones first and asks before sending. Between 9 PM and 7 AM India time it asks once more. Past sends are listed | `adminSendPush` (FCM topic `all`), `campaigns/*` |
| **Inbox** | Chat reports and feedback, newest first. Copy the sender's Player ID, mark as handled, reopen | reads `reports`, `feedback`; updates only `status` and `note` |
| **Settings** | Announcement line on the home screen, evening reminder on/off, show the Premium page, latest build, minimum build, update message, update link | `adminSetConfig` → `config/app` |

Every grant, config change and notification is written to `adminLog` or `campaigns` with the admin's ID and the time.

**Players are asked for their Player ID** when they need help: it is in Settings → About (tap to copy).

## What an admin cannot do

- Read or change rooms, hands, roles or scores. The game stays server-authoritative and private.
- Write `config/app`, entitlements, metrics or campaigns directly: only the functions do, after validating the input.
- Make someone else an admin from the app.

## Daily numbers

`metrics/{YYYY-MM-DD}` (days in India time) holds totals only:

- `active`: phones that opened the app (each reports at most once a day), and `builds.{n}` per app build
- `rooms`: rooms created
- `games`, `players`: games finished and the people in them (bots not counted)

No user or device ID is stored with them.

## Premium

Buying Premium is not in the app yet. Until it is, **Players → Give Premium** is the only way to turn it on, which is useful for testers and friends. The entitlement is `entitlements/{playerId}`: `{premium, until, source: "admin", by, note, updatedAt}`. When Google Play purchases are added, the server should write the same document with `source: "play"`, and nothing in the app needs to change to honour it.

**Settings → Show the Premium page** lets players without Premium see what it offers ("coming soon"). Leave it off until there is something to buy.

## Tests

- `functions/test/integration/admin.test.ts`: every admin operation against the Firestore emulator.
- `functions/test/integration/rules.test.ts` ("owner console", "feedback"): who can read and write what.
- `test/widget/admin_test.dart`: the console screens with a fake backend.
