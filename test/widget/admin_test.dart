import 'package:chittilata/app.dart';
import 'package:chittilata/core/services/account.dart';
import 'package:chittilata/core/services/app_updater.dart';
import 'package:chittilata/core/services/feedback.dart';
import 'package:chittilata/core/services/preferences.dart';
import 'package:chittilata/ui/screens/admin_screen.dart';
import 'package:chittilata/ui/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_account.dart';
import '../support/fake_admin.dart';
import '../support/fake_repository.dart';
import '../support/screen.dart';

late Preferences prefs;
late FakeAccountBackend backend;
late Account account;
late FakeAdminBackend admin;

Future<void> pump(
  WidgetTester tester,
  Widget home, {
  bool console = true,
}) async {
  useTestScreen(tester);
  await tester.pumpWidget(
    ChittilataApp(
      services: AppServices(
        repo: FakeGameRepository(),
        prefs: prefs,
        feedback: GameFeedback(prefs),
        account: account,
        admin: console ? admin : null,
      ),
      home: home,
    ),
  );
  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> openTab(WidgetTester tester, String tab) async {
  await tester.ensureVisible(find.widgetWithText(Tab, tab));
  await tester.tap(find.widgetWithText(Tab, tab));
  await settle(tester);
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  // Let any scroll (a focused text field moving into view) come to rest.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text(text).last);
  await settle(tester);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'onboarded': true,
      'sound': false,
      'music': false,
      'playerName': 'Chandra',
    });
    prefs = await Preferences.load();
    backend = FakeAccountBackend(google: FakeAccountBackend.profile);
    account = Account(backend, prefs, syncDelay: Duration.zero);
    admin = FakeAdminBackend();
    final build = AppUpdater.currentBuild;
    AppUpdater.currentBuild = () async => 13;
    addTearDown(() {
      AppUpdater.currentBuild = build;
      account.dispose();
    });
  });

  testWidgets('seven taps on the version line open the console', (
    tester,
  ) async {
    await pump(tester, const SettingsScreen());
    await tester.scrollUntilVisible(
      find.textContaining('Version'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.textContaining('Version'));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.textContaining('Version'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(AdminScreen), findsNothing);
    await tester.tap(find.textContaining('Version'));
    await settle(tester);
    expect(find.byType(AdminScreen), findsOneWidget);
    expect(find.text('Owner console'), findsOneWidget);
  });

  testWidgets('a guest is asked to sign in first', (tester) async {
    backend.google = null;
    await pump(tester, const AdminScreen());
    expect(
      find.text('Sign in with the Google account that is an admin.'),
      findsOneWidget,
    );
    expect(admin.calls, isEmpty);

    await tapText(tester, 'Sign in with Google');
    expect(admin.calls, contains('isAdmin'));
    expect(find.text('Overview'), findsOneWidget);
  });

  testWidgets('someone who is not an admin only sees their player ID', (
    tester,
  ) async {
    admin.admin = false;
    await pump(tester, const AdminScreen());
    expect(find.text('This account is not an admin'), findsOneWidget);
    expect(find.text('me'), findsOneWidget);
    expect(find.text('Overview'), findsNothing);
    expect(admin.calls, ['isAdmin']);

    // Granted meanwhile: Check again lets them in.
    admin.admin = true;
    await tapText(tester, 'Check again');
    expect(find.text('Overview'), findsOneWidget);
  });

  testWidgets('the overview shows today and the last days', (tester) async {
    await pump(tester, const AdminScreen());
    expect(find.text('Opened today'), findsOneWidget);
    expect(find.text('41'), findsOneWidget);
    expect(find.text('Playing now'), findsOneWidget);
    expect(find.text('Verified today'), findsOneWidget);
    expect(find.text('37'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('28 opened · 20 verified · 5 rooms'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      find.textContaining('41 opened · 37 verified · 9 rooms'),
      findsOneWidget,
    );
  });

  testWidgets('a player is found by email and given Premium', (tester) async {
    await pump(tester, const AdminScreen());
    await openTab(tester, 'Players');
    expect(find.text('Vasavi'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nobody@example.com');
    await tester.tap(find.byTooltip('Find'));
    await settle(tester);
    expect(
      find.text('No player found for "nobody@example.com"'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'Vasavi@example.com');
    await tester.tap(find.byTooltip('Find'));
    await settle(tester);
    expect(find.text('No Premium'), findsOneWidget);
    expect(find.text('vasavi@example.com'), findsOneWidget);
    await tapText(tester, 'Give 30 days');
    expect(admin.calls, contains('premium:vasavi-uid:30'));
    expect(find.text('Premium given for 30 days'), findsOneWidget);
    // The list shows the crown now.
    expect(find.text('Vasavi 👑'), findsOneWidget);

    await tapText(tester, 'Vasavi 👑');
    await tapText(tester, 'Remove Premium');
    expect(admin.calls, contains('premium:vasavi-uid:revoke'));
    expect(find.text('Vasavi'), findsOneWidget);
  });

  testWidgets('a notification to everyone is counted, confirmed, then sent', (
    tester,
  ) async {
    await pump(tester, const AdminScreen());
    await openTab(tester, 'Send');
    expect(find.text('Diwali tables'), findsOneWidget);

    await tapText(tester, 'Send to everyone…');
    expect(find.text('Write a title and a message first'), findsOneWidget);
    expect(admin.calls.where((c) => c.startsWith('push')), isEmpty);

    await tester.enterText(find.byType(TextField).at(0), 'New game mode');
    await tester.enterText(find.byType(TextField).at(1), 'Try Daily Chit!');
    await tapText(tester, 'Send to everyone…');
    expect(find.textContaining('about 30 phones'), findsOneWidget);
    expect(admin.sent, isEmpty, reason: 'nothing goes out before confirming');

    await tapText(tester, 'Cancel');
    expect(admin.sent, isEmpty);

    await tapText(tester, 'Send to everyone…');
    await tapText(tester, 'Send');
    expect(admin.sent.single.title, 'New game mode');
    expect(admin.sent.single.uid, isNull);
    expect(find.text('Sent'), findsOneWidget);
  });

  testWidgets('at night the console asks once more before waking everyone', (
    tester,
  ) async {
    admin.night = true;
    await pump(tester, const AdminScreen());
    await openTab(tester, 'Send');
    await tester.enterText(find.byType(TextField).at(0), 'Late news');
    await tester.enterText(find.byType(TextField).at(1), 'Sorry for the hour');
    await tapText(tester, 'Send to everyone…');
    await tapText(tester, 'Send');
    expect(find.text('Send at night?'), findsOneWidget);
    expect(admin.sent, isEmpty);
    await tapText(tester, 'Send anyway');
    expect(admin.sent.single.force, isTrue);
  });

  testWidgets('reports and feedback are marked handled from the inbox', (
    tester,
  ) async {
    await pump(tester, const AdminScreen());
    await openTab(tester, 'Inbox');
    expect(find.text('something rude'), findsOneWidget);
    expect(find.text('About Bob (bob-uid)'), findsOneWidget);
    expect(find.text('Please add a Hindi movie list'), findsOneWidget);

    await tapText(tester, 'Mark handled');
    expect(admin.calls.last, 'inbox:f1:done');
    expect(find.text('Please add a Hindi movie list'), findsNothing);
    expect(find.text('something rude'), findsOneWidget);

    await tapText(tester, 'Show handled ones too');
    expect(find.text('Please add a Hindi movie list'), findsOneWidget);
    await tapText(tester, 'Reopen');
    expect(admin.calls.last, 'inbox:f1:new');
  });

  testWidgets('settings are saved, with a warning before locking itself out', (
    tester,
  ) async {
    await pump(tester, const AdminScreen());
    await openTab(tester, 'Settings');
    expect(find.text('This phone has build 13.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Announcement'),
      'Sankranti kites are here',
    );
    // Done on the keyboard: the field lets go and the list comes to rest.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tapText(tester, 'Show the Premium page');
    await tapText(tester, 'Save settings');
    expect(admin.config.announcement, 'Sankranti kites are here');
    expect(admin.config.premium, isTrue);
    expect(admin.config.minBuild, 10);
    expect(admin.config.dailyPush, isTrue);

    // Let the "Saved" message leave: it sits over the Save button.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // A minimum above this phone's own build needs a second yes.
    await tester.ensureVisible(find.widgetWithText(TextField, 'Minimum build'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Minimum build'),
      '20',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tapText(tester, 'Save settings');
    expect(find.text('Block this phone too?'), findsOneWidget);
    await tapText(tester, 'Cancel');
    expect(admin.config.minBuild, 10);
  });

  // Every tab on a small phone with large text: nothing may overflow.
  for (final (name, size, dpr, scale) in const [
    ('small phone, 130% text', Size(640, 1280), 2.0, 1.3),
    ('phone, 200% text', Size(1080, 2400), 2.6, 2.0),
  ]) {
    testWidgets('the console fits on a $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = dpr;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ChittilataApp(
          services: AppServices(
            repo: FakeGameRepository(),
            prefs: prefs,
            feedback: GameFeedback(prefs),
            account: account,
            admin: admin,
          ),
          home: const AdminScreen(),
        ),
      );
      await settle(tester);
      for (final tab in ['Players', 'Send', 'Inbox', 'Settings', 'Overview']) {
        await openTab(tester, tab);
        expect(tester.takeException(), isNull, reason: tab);
      }
      // The player sheet too.
      await openTab(tester, 'Players');
      await tester.tap(find.text('Vasavi'));
      await settle(tester);
      expect(find.text('No Premium'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // And the page shown to someone who isn't an admin.
      await tester.pumpWidget(const SizedBox());
      admin.admin = false;
      await tester.pumpWidget(
        ChittilataApp(
          services: AppServices(
            repo: FakeGameRepository(),
            prefs: prefs,
            feedback: GameFeedback(prefs),
            account: account,
            admin: admin,
          ),
          home: const AdminScreen(),
        ),
      );
      await settle(tester);
      expect(find.text('This account is not an admin'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('requiring the real app asks first, and can be undone', (
    tester,
  ) async {
    await pump(tester, const AdminScreen());
    await openTab(tester, 'Settings');
    await tapText(tester, 'Only allow the real app');
    await tapText(tester, 'Save settings');
    expect(find.text('Only allow the real app?'), findsOneWidget);
    expect(admin.config.enforceAppCheck, isFalse);
    await tapText(tester, 'Cancel');
    expect(admin.config.enforceAppCheck, isFalse);
    expect(admin.calls, isNot(contains('saveConfig')));

    await tapText(tester, 'Save settings');
    await tapText(tester, 'Require it');
    expect(admin.config.enforceAppCheck, isTrue);

    // Switching it off needs no second question.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapText(tester, 'Only allow the real app');
    await tapText(tester, 'Save settings');
    expect(find.text('Only allow the real app?'), findsNothing);
    expect(admin.config.enforceAppCheck, isFalse);
  });

  testWidgets('without a console backend the hidden gesture does nothing', (
    tester,
  ) async {
    await pump(tester, const SettingsScreen(), console: false);
    await tester.scrollUntilVisible(
      find.textContaining('Version'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.textContaining('Version'));
    await tester.pump();
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.textContaining('Version'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle(tester);
    expect(find.byType(AdminScreen), findsNothing);
  });
}
