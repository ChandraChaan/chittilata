import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/services/account.dart';
import 'core/services/feedback.dart';
import 'core/services/invite_links.dart';
import 'core/services/push.dart';
import 'ui/screens/room_screen.dart';
import 'core/services/preferences.dart';
import 'core/services/premium.dart';
import 'data/admin.dart';
import 'data/game_repository.dart';
import 'firebase_options.dart';

/// Debug and profile builds can play against local Firebase emulators
/// (`cd functions && npm run serve`), e.g. with bots from
/// `scripts/bots.mjs --emulator`:
///   flutter run --dart-define=USE_EMULATOR=true
const _useEmulator = bool.fromEnvironment('USE_EMULATOR');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (_useEmulator && !kReleaseMode) {
    const host = '10.0.2.2'; // the dev machine, seen from an Android emulator
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    FirebaseFunctions.instanceFor(
      region: 'asia-south1',
    ).useFunctionsEmulator(host, 5001);
  }

  // App Check: proves to our server that a request comes from the real
  // app installed from Google Play (Play Integrity). The server only
  // requires it once the owner switches that on, so a failure here never
  // stops the game from starting. Debug builds use the debug provider.
  if (!_useEmulator) {
    try {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: kReleaseMode
            ? const AndroidPlayIntegrityProvider()
            : const AndroidDebugProvider(),
      );
    } catch (e) {
      debugPrint('App Check unavailable: $e');
    }
  }

  // Crash reporting: only collected from release builds. Reports carry stack
  // traces only; we never attach card names, hands, room codes or names.
  final crashlytics = FirebaseCrashlytics.instance;
  await crashlytics.setCrashlyticsCollectionEnabled(kReleaseMode);
  // Uncaught Dart errors don't close the app, so they are recorded as
  // non-fatal: Crashlytics' crash-free numbers then count real crashes only
  // (native crashes are still reported as crashes).
  FlutterError.onError = crashlytics.recordFlutterError;
  PlatformDispatcher.instance.onError = (error, stack) {
    crashlytics.recordError(error, stack, fatal: false);
    return true;
  };

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final prefs = await Preferences.load();
  final invites = InviteLinks()..start();
  final repo = FirebaseGameRepository();
  final push = PushService(repo, prefs);
  final premium = Premium(prefs, repo.watchEntitlement);
  final account = Account(
    FirebaseAccountBackend(),
    prefs,
    // A different player id: move this phone's push token over to it.
    beforeUserChange: () async {
      try {
        await repo.deletePushToken();
      } catch (_) {}
    },
    // A different player id: its push token and its own Premium.
    afterUserChange: () async {
      await push.refresh();
      await premium.restart();
    },
  );
  // Tapping a "your turn" notification opens that game.
  push.openedRooms.listen((roomId) {
    if (prefs.activeRoomId != roomId) return;
    final nav = navigatorKey.currentState;
    var inRoom = false;
    nav?.popUntil((r) {
      inRoom = inRoom || r.settings.name == RoomScreen.routeName;
      return true;
    });
    if (nav != null && !inRoom && prefs.onboarded) {
      nav.push(
        gameRoute(RoomScreen(roomId: roomId), name: RoomScreen.routeName),
      );
    }
  });
  runApp(
    ChittilataApp(
      services: AppServices(
        repo: repo,
        prefs: prefs,
        feedback: GameFeedback(prefs),
        invites: invites,
        push: push,
        account: account,
        premium: premium,
        admin: FirebaseAdminBackend(),
      ),
    ),
  );
}
