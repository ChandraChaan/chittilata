import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/services/daily.dart';
import '../../core/services/feedback.dart';
import '../../core/services/stats.dart';
import '../../core/theme/app_theme.dart';
import '../screens/daily_puzzle_screen.dart';
import 'account_panel.dart';
import 'common.dart';
import 'confetti.dart';
import 'polish.dart';

/// Opens today's chit (if it isn't open yet) and shows what was inside.
Future<void> claimDailyChit(BuildContext context) async {
  final s = Services.read(context);
  final reward = s.prefs.daily.claim(premium: s.isPremium);
  if (reward == null) return;
  s.feedback
    ..play(Sfx.coin)
    ..celebrate();
  await showDialog<void>(
    context: context,
    builder: (_) => _RewardDialog(reward: reward, premium: s.isPremium),
  );
  // A good moment to offer reminders: asks for the notification
  // permission once (Android 13+), and never again if declined.
  unawaited(s.push?.enable());
}

/// The daily habit in one row at the top of the home screen: the streak,
/// what is still waiting today, and a one-tap button for today's chit.
/// Tapping the row opens [TodayScreen].
class TodayCard extends StatelessWidget {
  const TodayCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Services.of(context);
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([s.prefs, s.premium]),
      builder: (context, _) {
        final daily = s.prefs.daily;
        final premium = s.isPremium;
        final streak = daily.streak(premium: premium);
        final claimed = daily.claimedToday;
        final missions = daily.missions;
        final waiting = missions.where((m) => m.claimable).length;
        final left = [
          if (!daily.puzzleDone) '🧩 Daily Chit',
          if (waiting > 0)
            '$waiting to collect'
          else
            '${missions.where((m) => m.claimed).length}/${missions.length} '
                'missions',
        ].join(' · ');
        return Semantics(
          button: true,
          label:
              'Today. ${streak > 0 ? '$streak day streak' : 'No streak yet'}',
          child: Panel(
            padding: EdgeInsets.zero,
            child: InkWell(
              onTap: withClick(
                context,
                () => Navigator.push(context, gameRoute(const TodayScreen())),
                sound: Sfx.open,
              ),
              child: Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: Opacity(
                        opacity: streak > 0 ? 1 : 0.4,
                        child: const Text(
                          '🔥',
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(fontSize: 30),
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            streak > 0
                                ? '$streak-day streak'
                                : 'Start your streak',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                          Text(
                            left,
                            style: TextStyle(color: c.muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    if (claimed)
                      Icon(Icons.chevron_right_rounded, color: c.muted)
                    else
                      FilledButton(
                        onPressed: () => claimDailyChit(context),
                        child: Text(
                          '+${daily.nextReward(premium: premium)} XP',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Today in full: the streak week, today's chit, the puzzle and missions.
class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Today')),
    extendBodyBehindAppBar: true,
    body: GameBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Space.lg),
          children: const [TodayPanel()],
        ),
      ),
    ),
  );
}

/// The reason to open ChitPlay every day: the streak, today's chit (free
/// XP), the Daily Chit movie puzzle and three missions.
class TodayPanel extends StatelessWidget {
  const TodayPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Services.of(context);
    final listenable = Listenable.merge([s.prefs, s.premium, s.account]);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final daily = s.prefs.daily;
        final premium = s.isPremium;
        final streak = daily.streak(premium: premium);
        final claimed = daily.claimedToday;
        final c = context.colors;
        return Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _StreakHeader(
                streak: streak,
                best: daily.bestStreak,
                claimed: claimed,
                shield: !claimed && daily.shieldWouldSave(premium: premium),
              ),
              const SizedBox(height: Space.md),
              _WeekStrip(streak: streak, claimed: claimed, premium: premium),
              const SizedBox(height: Space.md),
              if (claimed)
                Text(
                  '✅ Today\'s chit is open. Tomorrow\'s holds '
                  '+${DailyProgress.rewardFor(streak + 1, premium: premium)} XP.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted, fontWeight: FontWeight.w700),
                )
              else
                BigButton(
                  label:
                      'Open today\'s chit · +${daily.nextReward(premium: premium)} XP',
                  icon: Icons.redeem_rounded,
                  sound: Sfx.unfold,
                  onPressed: () => claimDailyChit(context),
                ),
              const SizedBox(height: Space.sm),
              const Divider(height: Space.lg),
              _PuzzleRow(done: daily.puzzleDone),
              for (final m in daily.missions) _MissionRow(state: m),
              if (_showSignIn(s)) ...[
                const Divider(height: Space.lg),
                _SignInNudge(streak: streak),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Guests with something to lose are reminded they can save it.
  static bool _showSignIn(AppServices s) {
    final account = s.account;
    if (account == null || account.signedIn) return false;
    if (s.prefs.signInNudgeDismissed) return false;
    return s.prefs.daily.savedStreak >= 2 || s.prefs.stats.level >= 2;
  }
}

class _StreakHeader extends StatelessWidget {
  const _StreakHeader({
    required this.streak,
    required this.best,
    required this.claimed,
    required this.shield,
  });
  final int streak;
  final int best;
  final bool claimed;
  final bool shield;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lit = streak > 0;
    return Semantics(
      container: true,
      label: lit ? '$streak day streak' : 'No streak yet',
      child: Row(
        children: [
          ExcludeSemantics(
            child: Opacity(
              opacity: lit ? 1 : 0.4,
              child: const Text(
                '🔥',
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: 38),
              ),
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lit ? '$streak-day streak' : 'Start your streak',
                  style: context.text.titleLarge,
                ),
                Text(
                  shield
                      ? '🛡️ Your streak shield saved yesterday. Open today\'s '
                            'chit to keep going.'
                      : claimed
                      ? 'See you tomorrow to keep it going.'
                      : lit
                      ? 'Open today\'s chit to keep it going.'
                      : 'Open a chit every day. Day 7 is the big one.',
                  style: TextStyle(color: c.muted, height: 1.3),
                ),
              ],
            ),
          ),
          if (best > 1) ...[
            const SizedBox(width: Space.sm),
            InfoChip(label: 'BEST $best', color: c.marigold),
          ],
        ],
      ),
    );
  }
}

/// The seven chits of a streak week, with the XP inside each.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.streak,
    required this.claimed,
    required this.premium,
  });
  final int streak;
  final bool claimed;
  final bool premium;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // How many of this week's seven are open, and which one is next.
    final opened = streak == 0
        ? 0
        : claimed
        ? (streak - 1) % 7 + 1
        : streak % 7;
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: AnimatedContainer(
                  duration: Motion.of(context, Motion.medium),
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i < opened
                        ? c.marigold
                        : c.surfaceHigh.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: i == opened && !claimed ? c.marigold : c.outline,
                      width: i == opened && !claimed ? 2 : 1,
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        i < opened
                            ? '✓'
                            : '+${rewardCycle[i] * (premium ? 2 : 1)}',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: i < opened ? c.ink : c.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PuzzleRow extends StatelessWidget {
  const _PuzzleRow({required this.done});
  final bool done;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Row(
      emoji: '🧩',
      title: 'Daily Chit',
      subtitle: done
          ? 'Done for today. A new movie tomorrow.'
          : 'Guess today\'s movie, letter by letter.',
      onTap: () =>
          Navigator.push(context, gameRoute(const DailyPuzzleScreen())),
      trailing: done
          ? Icon(Icons.check_circle_rounded, color: c.leaf)
          : InfoChip(label: 'PLAY', color: c.marigold, filled: true),
    );
  }
}

class _MissionRow extends StatelessWidget {
  const _MissionRow({required this.state});
  final MissionState state;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final m = state.mission;
    return _Row(
      emoji: m.emoji,
      title: m.title,
      subtitle: state.claimed
          ? 'Collected'
          : '${state.progress}/${m.goal} · +${m.xp} XP',
      dimmed: state.claimed,
      onTap: state.claimable ? () => _collect(context) : null,
      trailing: state.claimed
          ? Icon(Icons.check_circle_rounded, color: c.leaf)
          : state.claimable
          ? InfoChip(label: 'COLLECT', color: c.marigold, filled: true)
          : null,
    );
  }

  void _collect(BuildContext context) {
    final s = Services.read(context);
    final unlocked = s.prefs.daily.claimMission(state.mission);
    if (unlocked == null) return;
    s.feedback
      ..play(Sfx.coin)
      ..light();
    showGameSnack(
      context,
      [
        '+${state.mission.xp} XP',
        for (final b in unlocked) '🏅 New badge: ${b.emoji} ${b.title}',
      ].join(' · '),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.emoji,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
    this.dimmed = false,
  });
  final String emoji;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: onTap != null,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: withClick(context, onTap),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Opacity(
                  opacity: dimmed ? 0.45 : 1,
                  child: Text(
                    emoji,
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(fontSize: 24),
                  ),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: dimmed ? c.muted : c.onSurface,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: Space.sm),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SignInNudge extends StatelessWidget {
  const _SignInNudge({required this.streak});
  final int streak;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final prefs = Services.of(context).prefs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          streak >= 2
              ? 'Don\'t lose your $streak-day streak if you change phones.'
              : 'Keep your level and badges if you change phones.',
          style: TextStyle(color: c.muted, height: 1.3),
        ),
        const SizedBox(height: Space.xs),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => signInWithGoogle(context),
              icon: const Icon(Icons.login_rounded),
              label: const Text('Sign in with Google'),
            ),
            TextButton(
              onPressed: () => prefs.signInNudgeDismissed = true,
              child: Text('Not now', style: TextStyle(color: c.muted)),
            ),
          ],
        ),
      ],
    );
  }
}

class _RewardDialog extends StatelessWidget {
  const _RewardDialog({required this.reward, required this.premium});
  final DailyReward reward;
  final bool premium;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final next = DailyProgress.rewardFor(reward.streak + 1, premium: premium);
    return Stack(
      alignment: Alignment.center,
      children: [
        AlertDialog(
          title: Text(
            reward.streak == 1 ? 'Your streak begins!' : 'Day ${reward.streak}',
            textAlign: TextAlign.center,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GoldText('+${reward.xp} XP', textAlign: TextAlign.center),
              const SizedBox(height: Space.sm),
              Text(
                '🔥 ${reward.streak}-day streak'
                '${premium ? ' · Premium doubles it' : ''}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              if (reward.shieldUsed)
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(
                    '🛡️ Your streak shield covered the day you missed.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.muted),
                  ),
                ),
              for (final Achievement b in reward.unlocked)
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(
                    '🏅 New badge: ${b.emoji} ${b.title}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: c.marigold,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              const SizedBox(height: Space.md),
              Text(
                'Come back tomorrow for +$next XP.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Nice!'),
            ),
          ],
        ),
        const Positioned.fill(child: IgnorePointer(child: Confetti())),
      ],
    );
  }
}
