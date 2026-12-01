import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../app.dart';
import '../../core/services/app_updater.dart';
import '../../core/services/daily.dart';
import '../../core/services/feedback.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/confetti.dart';
import '../widgets/polish.dart';

const _listNames = {
  'hollywood': 'English movie',
  'telugu': 'Telugu movie',
  'indian': 'Indian movie',
  'mixed': 'Movie',
};

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _prettyDay(String day) {
  final p = day.split('-');
  if (p.length != 3) return day;
  return '${int.parse(p[2])} ${_months[int.parse(p[1]) - 1]}';
}

/// What a finished puzzle shares: the result without the answer.
String puzzleShareText(PuzzleState p, int streak) {
  final marks = p.guessed
      .split('')
      .map((l) => p.letters.contains(l) ? '🟩' : '🟥')
      .join();
  return [
    'ChitPlay Daily Chit · ${_prettyDay(p.day)}',
    p.solved
        ? '🎬 Solved with ${p.wrong} wrong ${p.wrong == 1 ? 'guess' : 'guesses'}'
        : '🎬 Missed it today',
    marks,
    if (streak > 1) '🔥 $streak-day streak',
    'https://play.google.com/store/apps/details?id=${AppUpdater.packageId}',
  ].join('\n');
}

/// The Daily Chit: one movie a day, the same for everyone with the same
/// movie list. Guess it letter by letter with six lives.
class DailyPuzzleScreen extends StatefulWidget {
  const DailyPuzzleScreen({super.key});

  @override
  State<DailyPuzzleScreen> createState() => _DailyPuzzleScreenState();
}

class _DailyPuzzleScreenState extends State<DailyPuzzleScreen> {
  bool _justFinished = false;

  void _guess(String letter) {
    final s = Services.read(context);
    final before = s.prefs.daily.puzzle(s.prefs.movieList);
    final (after, unlocked) = s.prefs.daily.guess(s.prefs.movieList, letter);
    if (after.guessed == before.guessed) return;
    final hit = after.letters.contains(letter);
    if (after.finished) {
      s.feedback.play(after.solved ? Sfx.win : Sfx.timeout);
      after.solved ? s.feedback.celebrate() : s.feedback.error();
      _justFinished = true;
      for (final b in unlocked ?? const []) {
        showGameSnack(context, '🏅 New badge: ${b.emoji} ${b.title}');
      }
    } else {
      s.feedback.play(hit ? Sfx.pick : Sfx.error);
      hit ? s.feedback.light() : s.feedback.warning();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = Services.of(context);
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: const Text('Daily Chit')),
      extendBodyBehindAppBar: true,
      body: GameBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: s.prefs,
            builder: (context, _) {
              final p = s.prefs.daily.puzzle(s.prefs.movieList);
              final list =
                  dailyMoviesFor(
                    s.prefs.movieList,
                  ).any((m) => m.title == p.title)
                  ? _listNames[s.prefs.movieList]!
                  : 'Movie';
              return Stack(
                children: [
                  ListView(
                    padding: const EdgeInsets.all(Space.lg),
                    children: [
                      Panel(
                        child: Column(
                          children: [
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: Space.sm,
                              runSpacing: Space.xs,
                              children: [
                                InfoChip(
                                  label: _prettyDay(p.day).toUpperCase(),
                                ),
                                InfoChip(
                                  label: list.toUpperCase(),
                                  color: c.teal,
                                ),
                                if (p.showYear && p.year > 0)
                                  InfoChip(
                                    label: 'RELEASED ${p.year}',
                                    color: c.marigold,
                                  ),
                              ],
                            ),
                            const SizedBox(height: Space.lg),
                            _Tiles(tiles: p.tiles, solved: p.solved),
                            const SizedBox(height: Space.lg),
                            _Lives(left: p.livesLeft),
                            if (!p.finished && !p.showYear)
                              Padding(
                                padding: const EdgeInsets.only(top: Space.sm),
                                child: Text(
                                  'The release year appears after '
                                  '${puzzleLives ~/ 2} wrong guesses.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: c.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.lg),
                      if (p.finished)
                        _Result(
                          puzzle: p,
                          streak: s.prefs.daily.streak(premium: s.isPremium),
                        )
                      else
                        _Keyboard(puzzle: p, onLetter: _guess),
                    ],
                  ),
                  if (_justFinished && p.solved)
                    const Positioned.fill(
                      child: IgnorePointer(child: Confetti()),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Tiles extends StatelessWidget {
  const _Tiles({required this.tiles, required this.solved});
  final List<String?> tiles;
  final bool solved;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Words stay whole; each wraps to its own line when the row is full.
    final words = <List<String?>>[[]];
    for (final t in tiles) {
      t == ' ' ? words.add([]) : words.last.add(t);
    }
    words.removeWhere((w) => w.isEmpty);
    final longest = words.fold(1, (n, w) => w.length > n ? w.length : n);
    return Semantics(
      label: tiles.map((t) => t ?? 'blank').join(' '),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) {
            const gap = 4.0;
            final size = ((box.maxWidth - gap * (longest - 1)) / longest).clamp(
              8.0,
              36.0,
            );
            return Wrap(
              alignment: WrapAlignment.center,
              spacing: size * 0.6,
              runSpacing: Space.md,
              children: [
                for (final word in words)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < word.length; i++)
                        Container(
                          width: size,
                          height: size * 1.25,
                          margin: EdgeInsets.only(left: i == 0 ? 0 : gap),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: word[i] == null
                                ? c.surfaceHigh
                                : solved
                                ? c.marigold
                                : c.paper,
                            borderRadius: BorderRadius.circular(size * 0.2),
                            border: Border.all(color: c.outline),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Text(
                                word[i] ?? ' ',
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  color: c.ink,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Lives extends StatelessWidget {
  const _Lives({required this.left});
  final int left;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$left of $puzzleLives lives left',
    child: ExcludeSemantics(
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 2,
        children: [
          for (var i = 0; i < puzzleLives; i++)
            Text(
              i < left ? '❤️' : '🖤',
              textScaler: TextScaler.noScaling,
              style: const TextStyle(fontSize: 22),
            ),
        ],
      ),
    ),
  );
}

class _Keyboard extends StatelessWidget {
  const _Keyboard({required this.puzzle, required this.onLetter});
  final PuzzleState puzzle;
  final ValueChanged<String> onLetter;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    return LayoutBuilder(
      builder: (context, box) {
        // Seven keys a row on a phone, larger on a tablet.
        const gap = 6.0;
        final size = ((box.maxWidth - gap * 6) / 7).clamp(30.0, 56.0);
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final l in letters.split(''))
              () {
                final used = puzzle.guessed.contains(l);
                final hit = used && puzzle.letters.contains(l);
                return Semantics(
                  button: true,
                  enabled: !used,
                  label: used ? '$l, ${hit ? 'correct' : 'wrong'}' : l,
                  excludeSemantics: true,
                  child: Material(
                    color: !used
                        ? c.surfaceHigh
                        : hit
                        ? c.leaf
                        : c.surface.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      key: ValueKey('key-$l'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: used ? null : () => onLetter(l),
                      child: SizedBox(
                        width: size,
                        height: size * 1.15,
                        child: Center(
                          child: Text(
                            l,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: !used
                                  ? c.onSurface
                                  : hit
                                  ? c.ink
                                  : c.muted.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }(),
          ],
        );
      },
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.puzzle, required this.streak});
  final PuzzleState puzzle;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            puzzle.solved ? '🎉 You got it!' : '😩 Out of lives',
            textAlign: TextAlign.center,
            style: context.text.titleLarge,
          ),
          const SizedBox(height: Space.xs),
          GoldText('+${puzzle.xp} XP', textAlign: TextAlign.center),
          const SizedBox(height: Space.xs),
          Text(
            puzzle.solved
                ? '${puzzle.wrong} wrong ${puzzle.wrong == 1 ? 'guess' : 'guesses'}. '
                      'A new movie arrives tomorrow.'
                : 'It was ${puzzle.title}. A new movie arrives tomorrow.',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted, height: 1.35),
          ),
          const SizedBox(height: Space.md),
          BigButton(
            label: 'Share my result',
            icon: Icons.share_rounded,
            secondary: true,
            onPressed: () => SharePlus.instance
                .share(
                  ShareParams(
                    text: puzzleShareText(puzzle, streak),
                    subject: 'ChitPlay Daily Chit',
                  ),
                )
                .catchError((_) => ShareResult.unavailable),
          ),
        ],
      ),
    );
  }
}
