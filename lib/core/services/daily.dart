import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../data/daily_movies.dart';
import 'stats.dart';

/// A calendar day on this phone, as `YYYY-MM-DD` (sorts like a date).
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Whole days from [from] to [to] (both day keys); null if either is bad.
int? daysBetween(String from, String to) {
  final a = _parseDay(from), b = _parseDay(to);
  if (a == null || b == null) return null;
  return b.difference(a).inDays;
}

DateTime? _parseDay(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m == null) return null;
  // UTC, so daylight-saving changes never make a day 23 or 25 hours long.
  return DateTime.utc(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
  );
}

/// Days since 1 Jan 2026 (the same number for everyone on that date).
int dayNumber(String day) => daysBetween('2026-01-01', day) ?? 0;

/// XP for each day of a streak week; day 7 is the big one, then it repeats.
const rewardCycle = [10, 15, 20, 25, 30, 40, 75];

/// Premium players keep their streak through this many missed days, once
/// per [shieldEveryDays].
const shieldEveryDays = 7;

/// Wrong letters allowed in the Daily Chit puzzle.
const puzzleLives = 6;

/// What opening today's chit gave.
class DailyReward {
  const DailyReward({
    required this.xp,
    required this.streak,
    required this.unlocked,
    this.shieldUsed = false,
  });
  final int xp;
  final int streak;
  final List<Achievement> unlocked;

  /// A missed day was forgiven (Premium streak shield).
  final bool shieldUsed;
}

/// One of today's missions: reach [goal] more of a stat counter today.
class Mission {
  const Mission(this.id, this.emoji, this.title, this.stat, this.goal, this.xp);
  final String id;
  final String emoji;
  final String title;
  final String stat;
  final int goal;
  final int xp;
}

const puzzleMission = Mission(
  'puzzle',
  '🧩',
  'Solve today\'s Daily Chit',
  'puzzles',
  1,
  30,
);

const missionPool = [
  Mission('game1', '🎲', 'Finish a game', 'games', 1, 40),
  Mission('round1', '🎬', 'Win a round', 'roundWins', 1, 50),
  Mission('chat5', '💬', 'Send 5 quick chats', 'chats', 5, 20),
  Mission('nudge1', '👋', 'Nudge a slow player', 'nudges', 1, 15),
  Mission('games2', '🎯', 'Finish 2 games', 'games', 2, 70),
  Mission('king1', '👑', 'Finish a game as King', 'kings', 1, 80),
];

class MissionState {
  const MissionState(this.mission, this.progress, this.claimed);
  final Mission mission;
  final int progress;
  final bool claimed;
  bool get done => progress >= mission.goal;
  bool get claimable => done && !claimed;
}

/// Today's "guess the movie" puzzle, as the player left it.
class PuzzleState {
  const PuzzleState({
    required this.day,
    required this.title,
    required this.year,
    required this.guessed,
  });
  final String day;
  final String title;
  final int year;

  /// Letters tried so far, upper case, in order.
  final String guessed;

  static bool _isLetter(String ch) =>
      ch.length == 1 && ch.codeUnitAt(0) >= 65 && ch.codeUnitAt(0) <= 90;

  /// The distinct letters to find (digits and punctuation are shown).
  Set<String> get letters =>
      title.toUpperCase().split('').where(_isLetter).toSet();

  int get wrong => guessed.split('').where((l) => !letters.contains(l)).length;
  int get livesLeft => (puzzleLives - wrong).clamp(0, puzzleLives);
  bool get solved => letters.every(guessed.contains);
  bool get failed => !solved && wrong >= puzzleLives;
  bool get finished => solved || failed;
  bool get started => guessed.isNotEmpty;

  /// The year is a free hint once half the lives are gone.
  bool get showYear => finished || wrong >= puzzleLives ~/ 2;

  /// The title with unfound letters hidden; everything is shown at the end.
  List<String?> get tiles => [
    for (final ch in title.split(''))
      !_isLetter(ch.toUpperCase()) ||
              finished ||
              guessed.contains(ch.toUpperCase())
          ? ch
          : null,
  ];

  int get xp => solved ? 30 + 5 * livesLeft : 5;
}

/// A small deterministic generator, so every phone orders a list the same
/// way on the same day (dart:math's Random makes no such promise).
class _Lcg {
  _Lcg(int seed) : _s = (seed * 2654435761 + 12345) & 0x7fffffff;
  int _s;
  int next(int n) {
    _s = (_s * 1103515245 + 12345) & 0x7fffffff;
    return (_s >> 8) % n;
  }
}

List<T> _shuffled<T>(List<T> items, int seed) {
  final out = [...items];
  final rng = _Lcg(seed);
  for (var i = out.length - 1; i > 0; i--) {
    final j = rng.next(i + 1);
    final t = out[i];
    out[i] = out[j];
    out[j] = t;
  }
  return out;
}

/// The movies a list name draws its daily puzzle from.
List<DailyMovie> dailyMoviesFor(String list) => switch (list) {
  'telugu' => teluguDailyMovies,
  'indian' => [...indianDailyMovies, ...teluguDailyMovies],
  'mixed' => [
    ...hollywoodDailyMovies,
    ...indianDailyMovies,
    ...teluguDailyMovies,
  ],
  _ => hollywoodDailyMovies,
};

/// Today's puzzle movie for a list: everyone with that list gets the same
/// one, and a title doesn't come back until the whole list has been used.
DailyMovie dailyMovie(String day, String list) {
  final movies = dailyMoviesFor(list);
  final n = dayNumber(day).abs();
  final order = _shuffled(movies, n ~/ movies.length + list.length * 31);
  return order[n % movies.length];
}

/// The daily habit: a streak kept by opening one chit a day, three missions
/// and one movie puzzle. Kept on this phone; the streak also goes to the
/// cloud profile when signed in. XP is added through [PlayerStats.record],
/// keyed by the day, so nothing is ever counted twice.
class DailyProgress {
  DailyProgress(this._p, this._stats, {required this.now, this.onChange});

  final SharedPreferences _p;
  final PlayerStats _stats;

  /// The clock (tests move it).
  final DateTime Function() now;

  /// Called after the streak or puzzle changes.
  final void Function()? onChange;

  String get today => dayKey(now());

  /// The last day a chit was opened.
  String? get lastClaim => _p.getString('dailyLast');

  /// The streak as last saved (may be stale: see [streak]).
  int get savedStreak => _p.getInt('dailyStreak') ?? 0;

  int get bestStreak => _stats.counters['bestStreak'] ?? 0;

  bool get claimedToday {
    final last = lastClaim;
    if (last == null) return false;
    // A date in the future (the clock went back) still counts as done.
    return (daysBetween(last, today) ?? 1) <= 0;
  }

  bool _shieldReady() {
    final used = _p.getString('dailyShield');
    if (used == null) return true;
    return (daysBetween(used, today) ?? shieldEveryDays) >= shieldEveryDays;
  }

  /// Whether a Premium streak shield would cover the day missed yesterday.
  bool shieldWouldSave({required bool premium}) {
    final last = lastClaim;
    if (!premium || last == null || savedStreak == 0) return false;
    return daysBetween(last, today) == 2 && _shieldReady();
  }

  /// The streak right now: 0 once a day was missed.
  int streak({bool premium = false}) {
    final last = lastClaim;
    if (last == null) return 0;
    final gap = daysBetween(last, today) ?? 99;
    if (gap <= 1) return savedStreak;
    return shieldWouldSave(premium: premium) ? savedStreak : 0;
  }

  /// XP today's chit holds for a streak of [streak] days after opening.
  static int rewardFor(int streak, {bool premium = false}) {
    final base = rewardCycle[(streak - 1).clamp(0, 1 << 30) % 7];
    return premium ? base * 2 : base;
  }

  /// XP waiting in today's chit.
  int nextReward({bool premium = false}) =>
      rewardFor(streak(premium: premium) + 1, premium: premium);

  /// Opens today's chit: extends the streak and adds its XP. Null when it
  /// was already opened today.
  DailyReward? claim({bool premium = false}) {
    if (claimedToday) return null;
    final day = today;
    final shield = shieldWouldSave(premium: premium);
    final newStreak = streak(premium: premium) + 1;
    final xp = rewardFor(newStreak, premium: premium);
    final best = bestStreak;
    _p.setString('dailyLast', day);
    _p.setInt('dailyStreak', newStreak);
    if (shield) _p.setString('dailyShield', day);
    final unlocked = _stats.record('daily:$day', {
      'xp': xp,
      'dailyClaims': 1,
      if (newStreak > best) 'bestStreak': newStreak - best,
    });
    onChange?.call();
    return DailyReward(
      xp: xp,
      streak: newStreak,
      unlocked: unlocked,
      shieldUsed: shield,
    );
  }

  /// Takes the streak from a merged cloud profile.
  void applyStreak({required String? last, required int streak}) {
    if (last == null) return;
    _p.setString('dailyLast', last);
    _p.setInt('dailyStreak', streak);
  }

  // ---------- missions ----------

  Map<String, int> _missionBase() {
    final day = today;
    if (_p.getString('missionDay') != day) {
      _p.setString('missionDay', day);
      _p.setString('missionBase', jsonEncode(_stats.counters));
    }
    try {
      final raw = jsonDecode(_p.getString('missionBase') ?? '{}') as Map;
      return raw.map((k, v) => MapEntry(k as String, (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  /// Today's three missions: the puzzle, and two picked by the date.
  static List<Mission> missionsFor(String day) {
    final picked = <Mission>[puzzleMission];
    for (final m in _shuffled(missionPool, dayNumber(day).abs())) {
      if (picked.any((p) => p.stat == m.stat)) continue;
      picked.add(m);
      if (picked.length == 3) break;
    }
    return picked;
  }

  String _missionKey(Mission m) => 'mission:$today:${m.id}';

  List<MissionState> get missions {
    final base = _missionBase();
    final c = _stats.counters;
    final seen = _stats.seen.toSet();
    return [
      for (final m in missionsFor(today))
        MissionState(
          m,
          ((c[m.stat] ?? 0) - (base[m.stat] ?? 0)).clamp(0, m.goal),
          seen.contains(_missionKey(m)),
        ),
    ];
  }

  /// Collects a finished mission's XP (once). Returns badges unlocked, or
  /// null when it isn't finished or was already collected.
  List<Achievement>? claimMission(Mission m) {
    final state = missions.where((s) => s.mission.id == m.id).firstOrNull;
    if (state == null || !state.claimable) return null;
    final unlocked = _stats.record(_missionKey(m), {'xp': m.xp, 'missions': 1});
    onChange?.call();
    return unlocked;
  }

  // ---------- Daily Chit puzzle ----------

  /// Today's puzzle. The movie is fixed the first time it's looked at, so
  /// changing the movie list later doesn't swap it mid-game.
  PuzzleState puzzle(String list) {
    final day = today;
    final title = _p.getString('puzzleTitle');
    if (_p.getString('puzzleDay') == day && title != null) {
      return PuzzleState(
        day: day,
        title: title,
        year: _p.getInt('puzzleYear') ?? 0,
        guessed: _p.getString('puzzleGuessed') ?? '',
      );
    }
    final movie = dailyMovie(day, list);
    _p.setString('puzzleDay', day);
    _p.setString('puzzleTitle', movie.title);
    _p.setInt('puzzleYear', movie.year);
    _p.setString('puzzleGuessed', '');
    return PuzzleState(
      day: day,
      title: movie.title,
      year: movie.year,
      guessed: '',
    );
  }

  /// Whether today's puzzle is over (solved or out of lives).
  bool get puzzleDone => _stats.seen.contains('puzzle:$today');

  /// Tries a letter. Returns the new state and, when this guess finished
  /// the puzzle, the badges its XP unlocked.
  (PuzzleState, List<Achievement>?) guess(String list, String letter) {
    final before = puzzle(list);
    final l = letter.toUpperCase();
    if (before.finished || l.length != 1 || before.guessed.contains(l)) {
      return (before, null);
    }
    final after = PuzzleState(
      day: before.day,
      title: before.title,
      year: before.year,
      guessed: before.guessed + l,
    );
    _p.setString('puzzleGuessed', after.guessed);
    List<Achievement>? unlocked;
    if (after.finished) {
      unlocked = _stats.record('puzzle:${after.day}', {
        'xp': after.xp,
        if (after.solved) 'puzzles': 1,
      });
    }
    onChange?.call();
    return (after, unlocked);
  }

  // ---------- once a day ----------

  /// True the first time it's asked each day (the anonymous "someone
  /// opened the app today" count).
  bool takeCheckIn() {
    final day = today;
    if (_p.getString('checkInDay') == day) return false;
    _p.setString('checkInDay', day);
    return true;
  }

  /// Forgets the streak, missions and puzzle (signing out, deleting).
  void clear() {
    for (final k in const [
      'dailyLast',
      'dailyStreak',
      'dailyShield',
      'missionDay',
      'missionBase',
      'puzzleDay',
      'puzzleTitle',
      'puzzleYear',
      'puzzleGuessed',
    ]) {
      _p.remove(k);
    }
  }
}
