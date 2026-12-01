import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/festivals.dart';
import '../widgets/account_panel.dart';
import '../widgets/common.dart';
import '../widgets/feedback_sheet.dart';
import '../widgets/movie_list_picker.dart';
import 'admin_screen.dart';

/// Only builds made with --dart-define=CRASH_TEST=true show the test-crash
/// button used to verify Crashlytics end to end.
const _crashTestBuild = bool.fromEnvironment('CRASH_TEST');

const privacyPolicyUrl =
    'https://github.com/ChandraChaan/chittilata/blob/main/docs/PRIVACY_POLICY.md';
const supportEmail = 'dumpalachandu@gmail.com';

Future<void> _open(String url) =>
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// So players can tell which build they have installed. Seven taps open
/// the owner console, which still needs an admin's Google account.
class _VersionLine extends StatefulWidget {
  const _VersionLine();

  @override
  State<_VersionLine> createState() => _VersionLineState();
}

class _VersionLineState extends State<_VersionLine> {
  late final _info = PackageInfo.fromPlatform();
  int _taps = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (++_taps % 7 != 0) return;
        if (Services.read(context).admin == null) return;
        Navigator.push(context, gameRoute(const AdminScreen()));
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        child: FutureBuilder<PackageInfo>(
          future: _info,
          builder: (context, snap) {
            final info = snap.data;
            return Text(
              info == null
                  ? 'Version'
                  : 'Version ${info.version} (${info.buildNumber})',
              style: TextStyle(color: c.muted, fontWeight: FontWeight.w700),
            );
          },
        ),
      ),
    );
  }
}

/// The player's ID, to quote when writing to support.
class _PlayerId extends StatelessWidget {
  const _PlayerId();

  @override
  Widget build(BuildContext context) {
    final uid = Services.of(context).repo.uid;
    if (uid == null) return const SizedBox.shrink();
    final c = context.colors;
    return InkWell(
      onTap: () {
        Clipboard.setData(ClipboardData(text: uid));
        showGameSnack(context, 'Player ID copied');
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        child: Text(
          'Player ID: $uid (tap to copy)',
          style: TextStyle(color: c.muted, fontSize: 12),
        ),
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = Services.of(context).prefs;
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      extendBodyBehindAppBar: true,
      body: GameBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: prefs,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.all(Space.lg),
              children: [
                Panel(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.volume_up_rounded),
                        title: const Text('Sound effects'),
                        value: prefs.sound,
                        onChanged: withClickValue(
                          context,
                          (v) => prefs.sound = v,
                        ),
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.music_note_rounded),
                        title: const Text('Music'),
                        subtitle: const Text('Menu theme and in-game music'),
                        value: prefs.music,
                        onChanged: withClickValue(
                          context,
                          (v) => prefs.music = v,
                        ),
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.notifications_rounded),
                        title: const Text('Notifications'),
                        subtitle: const Text(
                          'Your turn and nudges, when the app is closed',
                        ),
                        value: prefs.notifications,
                        onChanged: withClickValue(context, (v) {
                          final push = Services.read(context).push;
                          push == null
                              ? prefs.notifications = v
                              : push.setEnabled(v);
                        }),
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.local_fire_department),
                        title: const Text('Daily chit reminder'),
                        subtitle: const Text(
                          'One evening reminder so you don\'t lose your streak',
                        ),
                        value: prefs.notifications && prefs.dailyReminder,
                        onChanged: !prefs.notifications
                            ? null
                            : withClickValue(context, (v) {
                                final push = Services.read(context).push;
                                push == null
                                    ? prefs.dailyReminder = v
                                    : push.setDailyReminder(v);
                              }),
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.vibration_rounded),
                        title: const Text('Vibration'),
                        value: prefs.haptics,
                        onChanged: withClickValue(
                          context,
                          (v) => prefs.haptics = v,
                        ),
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.chat_rounded),
                        title: const Text('Typed chat messages'),
                        subtitle: const Text(
                          'Show what other players type. Emojis and quick '
                          'lines always show',
                        ),
                        value: prefs.typedChat,
                        onChanged: withClickValue(
                          context,
                          (v) => prefs.typedChat = v,
                        ),
                      ),
                      if (prefs.mutedPlayers.isNotEmpty)
                        ListTile(
                          leading: const Icon(Icons.volume_off_rounded),
                          title: Text(
                            'Muted players: ${prefs.mutedPlayers.length}',
                          ),
                          trailing: TextButton(
                            onPressed: () {
                              for (final u in prefs.mutedPlayers) {
                                prefs.setMuted(u, false);
                              }
                            },
                            child: const Text('Unmute all'),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.lg),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Movies for new games',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        'The host can still switch lists in the lobby.',
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                      const SizedBox(height: Space.sm),
                      MovieListChoices(
                        selected: prefs.movieList,
                        onSelected: withClickValue(
                          context,
                          (v) => prefs.movieList = v,
                        )!,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.lg),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Theme',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: Space.sm),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'dark', label: Text('Night')),
                          ButtonSegment(value: 'light', label: Text('Day')),
                          ButtonSegment(value: 'system', label: Text('System')),
                        ],
                        selected: {prefs.themeMode},
                        onSelectionChanged: withClickValue(
                          context,
                          (s) => prefs.themeMode = s.first,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.lg),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Festival theme',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        'Auto decorates the app around Sankranti, Ugadi '
                        'and Diwali.',
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                      const SizedBox(height: Space.sm),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          for (final (value, label) in [
                            ('auto', 'Auto'),
                            ('off', 'Off'),
                            for (final f in Festival.values)
                              (f.name, '${f.emoji} ${f.label}'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: prefs.festival == value,
                              onSelected: withClickValue(
                                context,
                                (_) => prefs.festival = value,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.lg),
                if (Services.of(context).account != null) ...[
                  const AccountPanel(),
                  const SizedBox(height: Space.lg),
                ],
                if (_crashTestBuild) ...[
                  OutlinedButton(
                    onPressed: () => FirebaseCrashlytics.instance.crash(),
                    child: const Text('Send test crash (verification build)'),
                  ),
                  OutlinedButton(
                    onPressed: () =>
                        throw StateError('Crashlytics verification (Dart)'),
                    child: const Text('Throw test Dart error'),
                  ),
                  const SizedBox(height: Space.lg),
                ],
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'About',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: Space.sm),
                      Text(
                        'ChitPlay (Chittilata) brings the traditional Telugu '
                        'paper-chit games (చిట్టిలాట, Chittilu Aata) to every '
                        'phone, in English for everyone at the table. Movie '
                        'titles are used only as game words. Sounds are '
                        'original and made for this app.\n\n'
                        'Animations follow your system "remove animations" '
                        'setting.',
                        style: TextStyle(color: c.muted, height: 1.4),
                      ),
                      const SizedBox(height: Space.xs),
                      Wrap(
                        spacing: Space.sm,
                        children: [
                          TextButton.icon(
                            onPressed: () => showFeedbackSheet(context),
                            icon: const Icon(Icons.rate_review_rounded),
                            label: const Text('Send feedback'),
                          ),
                          TextButton.icon(
                            onPressed: () => _open(privacyPolicyUrl),
                            icon: const Icon(Icons.privacy_tip_rounded),
                            label: const Text('Privacy policy'),
                          ),
                          TextButton.icon(
                            onPressed: () => _open(
                              'mailto:$supportEmail'
                              '?subject=${Uri.encodeComponent('ChitPlay (Chittilata)')}',
                            ),
                            icon: const Icon(Icons.mail_rounded),
                            label: const Text('Contact & report'),
                          ),
                        ],
                      ),
                      const _VersionLine(),
                      const _PlayerId(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
