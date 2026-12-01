import 'package:chittilata/app.dart';
import 'package:chittilata/core/services/account.dart';
import 'package:chittilata/core/services/app_updater.dart';
import 'package:chittilata/core/services/daily.dart';
import 'package:chittilata/core/services/feedback.dart';
import 'package:chittilata/core/services/preferences.dart';
import 'package:chittilata/core/services/premium.dart';
import 'package:chittilata/data/app_config.dart';
import 'package:chittilata/data/entitlement.dart';
import 'package:chittilata/ui/screens/daily_puzzle_screen.dart';
import 'package:chittilata/ui/screens/home_screen.dart';
import 'package:chittilata/ui/screens/premium_screen.dart';
import 'package:chittilata/ui/screens/profile_screen.dart';
import 'package:chittilata/ui/screens/settings_screen.dart';
import 'package:chittilata/ui/widgets/today_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_account.dart';
import '../support/fake_repository.dart';
import '../support/screen.dart';

late FakeGameRepository repo;
late Preferences prefs;
late Premium premium;
var now = DateTime(2026, 12, 1, 9);

Future<void> pump(WidgetTester tester, Widget home, {Account? account}) async {
  useTestScreen(tester);
  await tester.pumpWidget(
    ChittilataApp(
      services: AppServices(
        repo: repo,
        prefs: prefs,
        feedback: GameFeedback(prefs),
        premium: premium,
        account: account,
      ),
      home: home,
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Closes the reward dialog and lets its confetti finish.
Future<void> closeReward(WidgetTester tester) async {
  await tester.tap(find.text('Nice!'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 4));
}

void main() {
  setUp(() async {
    now = DateTime(2026, 12, 1, 9);
    SharedPreferences.setMockInitialValues({
      'onboarded': true,
      'sound': false,
      'music': false,
      'playerName': 'Chandra',
    });
    prefs = Preferences(await SharedPreferences.getInstance(), now: () => now);
    repo = FakeGameRepository();
    premium = Premium(prefs, repo.watchEntitlement, now: () => now)..start();
    final build = AppUpdater.currentBuild;
    AppUpdater.currentBuild = () async => 14;
    addTearDown(() => AppUpdater.currentBuild = build);
  });

  testWidgets('the home card opens today\'s chit once and grows the streak', (
    tester,
  ) async {
    await pump(tester, const HomeScreen());
    expect(find.text('Start your streak'), findsOneWidget);
    expect(find.text('+10 XP'), findsOneWidget);
    // Opening the app counts for the day, once.
    expect(repo.calls.where((c) => c == 'checkIn'), hasLength(1));

    await tester.tap(find.text('+10 XP'));
    await settle(tester);
    expect(find.text('Your streak begins!'), findsOneWidget);
    expect(find.text('Come back tomorrow for +15 XP.'), findsOneWidget);
    await closeReward(tester);

    expect(find.text('1-day streak'), findsOneWidget);
    expect(find.text('+10 XP'), findsNothing);
    expect(prefs.stats.xp, 10);

    // Tomorrow the next chit is waiting.
    now = now.add(const Duration(days: 1));
    prefs.themeMode = prefs.themeMode; // any change redraws the card
    await settle(tester);
    expect(find.text('+15 XP'), findsOneWidget);
    await tester.tap(find.text('+15 XP'));
    await settle(tester);
    expect(find.text('Day 2'), findsOneWidget);
    await closeReward(tester);
    expect(find.text('2-day streak'), findsOneWidget);
  });

  testWidgets('the Today screen shows the week, the puzzle and missions', (
    tester,
  ) async {
    prefs.daily.claim();
    await pump(tester, const TodayScreen());
    expect(find.text('1-day streak'), findsOneWidget);
    expect(find.textContaining('Tomorrow\'s holds +15 XP'), findsOneWidget);
    expect(find.text('Daily Chit'), findsOneWidget);
    final missions = prefs.daily.missions;
    for (final m in missions) {
      expect(find.text(m.mission.title), findsOneWidget);
    }

    // Finishing a mission lets its XP be collected, once.
    final m = missions.last.mission;
    prefs.stats.record('did-it', {m.stat: m.goal});
    prefs.themeMode = prefs.themeMode;
    await settle(tester);
    expect(find.text('COLLECT'), findsOneWidget);
    final before = prefs.stats.xp;
    await tester.ensureVisible(find.text('COLLECT'));
    await tester.tap(find.text('COLLECT'));
    await settle(tester);
    expect(prefs.stats.xp, before + m.xp);
    expect(find.text('COLLECT'), findsNothing);
    expect(find.text('Collected'), findsOneWidget);
  });

  testWidgets('the Daily Chit is solved letter by letter', (tester) async {
    await pump(tester, const DailyPuzzleScreen());
    final p = prefs.daily.puzzle('hollywood');
    expect(find.text('ENGLISH MOVIE'), findsOneWidget);

    // One wrong letter costs a life.
    final wrong = 'QXZJ'.split('').firstWhere((l) => !p.letters.contains(l));
    await tester.tap(find.byKey(ValueKey('key-$wrong')));
    await settle(tester);
    expect(prefs.daily.puzzle('hollywood').livesLeft, puzzleLives - 1);

    for (final l in p.letters) {
      await tester.ensureVisible(find.byKey(ValueKey('key-$l')));
      await tester.tap(find.byKey(ValueKey('key-$l')));
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('🎉 You got it!'), findsOneWidget);
    expect(find.text('+${30 + 5 * (puzzleLives - 1)} XP'), findsOneWidget);
    expect(find.text('Share my result'), findsOneWidget);
    expect(prefs.daily.puzzleDone, isTrue);

    // What gets shared never gives the movie away.
    final done = prefs.daily.puzzle('hollywood');
    final share = puzzleShareText(done, 3);
    expect(share, isNot(contains(done.title)));
    expect(share, contains('Solved with 1 wrong guess'));
    expect(share, contains('3-day streak'));
  });

  testWidgets('running out of lives shows the answer', (tester) async {
    await pump(tester, const DailyPuzzleScreen());
    final p = prefs.daily.puzzle('hollywood');
    final wrong = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
        .split('')
        .where((l) => !p.letters.contains(l))
        .take(puzzleLives);
    for (final l in wrong) {
      await tester.ensureVisible(find.byKey(ValueKey('key-$l')));
      await tester.tap(find.byKey(ValueKey('key-$l')));
      await tester.pump();
    }
    await settle(tester);
    expect(find.text('😩 Out of lives'), findsOneWidget);
    expect(find.textContaining('It was ${p.title}.'), findsOneWidget);
    expect(find.text('+5 XP'), findsOneWidget);
  });

  testWidgets('Premium doubles the chit and shows the crown', (tester) async {
    repo.entitlement = const Entitlement(premium: true, source: 'admin');
    premium.start();
    await pump(tester, const HomeScreen());
    expect(find.text('+20 XP'), findsOneWidget);
    expect(find.text('👑 Lv 1'), findsOneWidget);

    // Taken away on the server: gone on the phone straight away.
    repo.entitlements.add(Entitlement.none);
    await settle(tester);
    expect(find.text('+10 XP'), findsOneWidget);
    expect(find.text('Lv 1'), findsOneWidget);
  });

  testWidgets('Premium that has run out no longer counts', (tester) async {
    repo.entitlement = Entitlement(
      premium: true,
      until: now.subtract(const Duration(days: 1)),
    );
    premium.start();
    await pump(tester, const HomeScreen());
    expect(premium.active, isFalse);
    expect(find.text('+10 XP'), findsOneWidget);
  });

  testWidgets('the Premium page is hidden until switched on or granted', (
    tester,
  ) async {
    await pump(tester, const ProfileScreen());
    expect(find.text('ChitPlay Premium'), findsNothing);

    repo.appConfig.add(const AppConfig(premium: true));
    await settle(tester);
    expect(find.text('ChitPlay Premium'), findsOneWidget);
    await tester.tap(find.text('ChitPlay Premium'));
    await settle(tester);
    expect(find.byType(PremiumScreen), findsOneWidget);
    expect(find.textContaining('Coming soon to Google Play'), findsOneWidget);
    expect(find.text('Double daily XP'), findsOneWidget);
    expect(find.text('Streak shield'), findsOneWidget);
  });

  testWidgets('a player who was given Premium sees it on their profile', (
    tester,
  ) async {
    repo.entitlement = Entitlement(
      premium: true,
      until: DateTime(2027, 1, 15),
      source: 'admin',
    );
    premium.start();
    await pump(tester, const ProfileScreen());
    expect(find.text('You have Premium'), findsOneWidget);
    expect(find.text('👑 Chandra'), findsOneWidget);
    await tester.tap(find.text('You have Premium'));
    await settle(tester);
    expect(
      find.text('You have Premium until 15 Jan 2027. Thank you!'),
      findsOneWidget,
    );
  });

  testWidgets('an announcement shows on home until it is closed', (
    tester,
  ) async {
    repo.config = const AppConfig(announcement: 'Diwali tables tonight!');
    await pump(tester, const HomeScreen());
    expect(find.text('Diwali tables tonight!'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(find.text('Diwali tables tonight!'), findsNothing);

    // The same text stays closed; a new one shows again.
    repo.appConfig.add(const AppConfig(announcement: 'Diwali tables tonight!'));
    await settle(tester);
    expect(find.text('Diwali tables tonight!'), findsNothing);
    repo.appConfig.add(const AppConfig(announcement: 'New: Daily Chit'));
    await settle(tester);
    expect(find.text('New: Daily Chit'), findsOneWidget);
  });

  testWidgets('guests with a streak are offered Google sign-in on Today', (
    tester,
  ) async {
    final backend = FakeAccountBackend();
    final account = Account(backend, prefs, syncDelay: Duration.zero);
    addTearDown(account.dispose);
    prefs.daily.claim();
    await pump(tester, const TodayScreen(), account: account);
    expect(find.text('Sign in with Google'), findsNothing);

    now = now.add(const Duration(days: 1));
    prefs.daily.claim();
    await settle(tester);
    expect(
      find.text('Don\'t lose your 2-day streak if you change phones.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Sign in with Google'));
    await tester.tap(find.text('Sign in with Google'));
    await settle(tester);
    expect(backend.calls, contains('signInWithGoogle'));
    // Signed in: the streak is in the cloud copy and the offer is gone.
    expect(backend.cloud.dailyStreak, 2);
    expect(find.text('Sign in with Google'), findsNothing);
  });

  testWidgets('feedback is sent from Settings', (tester) async {
    await pump(tester, const SettingsScreen());
    await tester.scrollUntilVisible(
      find.text('Send feedback'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Send feedback'));
    await tester.pump();
    await tester.tap(find.text('Send feedback'));
    await settle(tester);

    // Too short: nothing is sent.
    await tester.tap(find.text('Send'));
    await settle(tester);
    expect(find.text('Write a few words first'), findsOneWidget);
    expect(repo.feedback, isEmpty);

    await tester.tap(find.text('🐞 Problem'));
    await tester.enterText(
      find.byType(TextField).last,
      'The timer skipped my turn',
    );
    await tester.tap(find.text('Send'));
    await settle(tester);
    expect(repo.feedback.single, (
      kind: 'problem',
      text: 'The timer skipped my turn',
    ));
    expect(find.text('Thank you! Your message was sent.'), findsOneWidget);
  });
}
