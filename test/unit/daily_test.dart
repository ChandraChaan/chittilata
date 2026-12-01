import 'package:chittilata/core/services/cloud_profile.dart';
import 'package:chittilata/core/services/daily.dart';
import 'package:chittilata/core/services/preferences.dart';
import 'package:chittilata/data/daily_movies.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Preferences prefs;
  var now = DateTime(2026, 12, 1, 9);
  DailyProgress daily() => prefs.daily;
  void nextDay([int days = 1]) => now = now.add(Duration(days: days));

  setUp(() async {
    now = DateTime(2026, 12, 1, 9);
    SharedPreferences.setMockInitialValues({});
    prefs = Preferences(await SharedPreferences.getInstance(), now: () => now);
  });

  test('day keys sort like dates and count days across months', () {
    expect(dayKey(DateTime(2026, 3, 7, 23, 59)), '2026-03-07');
    expect(daysBetween('2026-11-30', '2026-12-01'), 1);
    expect(daysBetween('2026-12-31', '2027-01-02'), 2);
    expect(daysBetween('2026-12-01', '2026-11-30'), -1);
    expect(daysBetween('yesterday', '2026-12-01'), isNull);
  });

  group('the streak', () {
    test('grows a day at a time and pays the week\'s rewards', () {
      expect(daily().streak(), 0);
      expect(daily().nextReward(), 10);
      final xp = <int>[];
      for (var i = 0; i < 8; i++) {
        final r = daily().claim()!;
        expect(r.streak, i + 1);
        xp.add(r.xp);
        // Only once a day.
        expect(daily().claim(), isNull);
        expect(daily().claimedToday, isTrue);
        nextDay();
        expect(daily().claimedToday, isFalse);
      }
      expect(xp, [10, 15, 20, 25, 30, 40, 75, 10]);
      expect(prefs.stats.xp, xp.reduce((a, b) => a + b));
      expect(prefs.stats.counters['dailyClaims'], 8);
      expect(daily().bestStreak, 8);
    });

    test('a missed day starts again from one, keeping the best', () {
      for (var i = 0; i < 4; i++) {
        daily().claim();
        nextDay();
      }
      expect(daily().streak(), 4);
      nextDay(); // a whole day with no chit
      expect(daily().streak(), 0);
      expect(daily().nextReward(), 10);
      expect(daily().claim()!.streak, 1);
      expect(daily().bestStreak, 4);
    });

    test('streak badges unlock at 3 and 7 days', () {
      final unlocked = <String>[];
      for (var i = 0; i < 7; i++) {
        unlocked.addAll(daily().claim()!.unlocked.map((b) => b.id));
        nextDay();
      }
      expect(unlocked, ['streak_3', 'streak_7']);
    });

    test('Premium doubles the XP and forgives one missed day a week', () {
      daily().claim(premium: true);
      expect(prefs.stats.xp, 20);
      nextDay(2); // missed one
      expect(daily().streak(), 0, reason: 'no shield without Premium');
      expect(daily().streak(premium: true), 1);
      expect(daily().shieldWouldSave(premium: true), isTrue);
      final r = daily().claim(premium: true)!;
      expect(r.streak, 2);
      expect(r.shieldUsed, isTrue);
      // The shield needs a week to come back.
      nextDay(2);
      expect(daily().shieldWouldSave(premium: true), isFalse);
      expect(daily().streak(premium: true), 0);
      // Two missed days are never covered.
      daily().claim(premium: true);
      nextDay(8);
      daily().claim(premium: true);
      nextDay(3);
      expect(daily().streak(premium: true), 0);
    });

    test('a clock set back cannot open a second chit', () {
      daily().claim();
      now = now.subtract(const Duration(days: 3));
      expect(daily().claimedToday, isTrue);
      expect(daily().claim(), isNull);
    });
  });

  group('missions', () {
    test('three a day: the puzzle and two others, the same for everyone', () {
      final a = DailyProgress.missionsFor('2026-12-01');
      expect(a, hasLength(3));
      expect(a.first.id, 'puzzle');
      expect(a.map((m) => m.stat).toSet(), hasLength(3));
      expect(
        DailyProgress.missionsFor('2026-12-01').map((m) => m.id),
        a.map((m) => m.id),
      );
      // Over a month every mission in the pool comes up.
      final seen = <String>{};
      for (var d = 1; d <= 30; d++) {
        seen.addAll(
          DailyProgress.missionsFor(
            '2026-12-${d.toString().padLeft(2, '0')}',
          ).map((m) => m.id),
        );
      }
      expect(seen, {'puzzle', ...missionPool.map((m) => m.id)});
    });

    test('progress counts from the start of the day and pays once', () {
      prefs.stats.record('old', {'games': 5, 'roundWins': 9, 'chats': 50});
      final mission = daily().missions.firstWhere(
        (m) => m.mission.id != 'puzzle',
      );
      expect(mission.progress, 0, reason: 'yesterday\'s games don\'t count');
      expect(daily().claimMission(mission.mission), isNull);

      prefs.stats.record('today', {mission.mission.stat: mission.mission.goal});
      final done = daily().missions.firstWhere(
        (m) => m.mission.id == mission.mission.id,
      );
      expect(done.claimable, isTrue);
      final before = prefs.stats.xp;
      expect(daily().claimMission(done.mission), isNotNull);
      expect(prefs.stats.xp, before + done.mission.xp);
      expect(daily().claimMission(done.mission), isNull);
      expect(prefs.stats.xp, before + done.mission.xp);

      nextDay();
      expect(daily().missions.every((m) => m.progress == 0), isTrue);
      expect(daily().missions.every((m) => !m.claimed), isTrue);
    });
  });

  group('the Daily Chit puzzle', () {
    test('the same day and list give everyone the same movie', () {
      expect(
        dailyMovie('2026-12-01', 'hollywood').title,
        dailyMovie('2026-12-01', 'hollywood').title,
      );
      // No repeats until the whole list has been used.
      final n = hollywoodDailyMovies.length;
      final titles = <String>{};
      var day = DateTime.utc(2026, 1, 1);
      for (var i = 0; i < n; i++) {
        titles.add(dailyMovie(dayKey(day), 'hollywood').title);
        day = day.add(const Duration(days: 1));
      }
      expect(titles, hasLength(n));
      for (final list in ['telugu', 'indian', 'mixed']) {
        expect(
          dailyMoviesFor(list).map((m) => m.title),
          contains(dailyMovie('2026-12-01', list).title),
        );
      }
    });

    test('letters are found, wrong ones cost lives, and it pays once', () {
      final p = daily().puzzle('hollywood');
      expect(p.guessed, '');
      expect(p.tiles.where((t) => t == null), isNotEmpty);
      // Guess every letter of the title: solved without a miss.
      var state = p;
      for (final l in p.letters) {
        state = daily().guess('hollywood', l).$1;
      }
      expect(state.solved, isTrue);
      expect(state.wrong, 0);
      expect(prefs.stats.xp, 30 + 5 * puzzleLives);
      expect(prefs.stats.counters['puzzles'], 1);
      expect(daily().puzzleDone, isTrue);
      // More guesses change nothing.
      daily().guess('hollywood', 'Q');
      expect(prefs.stats.xp, 30 + 5 * puzzleLives);
    });

    test('six wrong letters end it, with a little XP for trying', () {
      final p = daily().puzzle('hollywood');
      final wrong = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
          .split('')
          .where((l) => !p.letters.contains(l))
          .take(puzzleLives)
          .toList();
      var state = p;
      for (final l in wrong) {
        expect(state.finished, isFalse);
        state = daily().guess('hollywood', l).$1;
      }
      expect(state.failed, isTrue);
      expect(state.showYear, isTrue);
      expect(state.tiles, everyElement(isNotNull));
      expect(prefs.stats.xp, 5);
      expect(prefs.stats.counters['puzzles'] ?? 0, 0);
    });

    test('the movie stays put when the list changes, and is new tomorrow', () {
      final first = daily().puzzle('hollywood');
      daily().guess('hollywood', first.letters.first);
      final again = daily().puzzle('telugu');
      expect(again.title, first.title);
      expect(again.guessed, first.letters.first);
      nextDay();
      final tomorrow = daily().puzzle('hollywood');
      expect(tomorrow.guessed, '');
      expect(tomorrow.title, isNot(first.title));
    });

    test('digits and punctuation are shown from the start', () {
      const p = PuzzleState(
        day: '2026-12-01',
        title: 'Kalki 2898 AD',
        year: 2024,
        guessed: 'K',
      );
      expect(p.tiles, [
        'K', null, null, 'k', null, ' ', '2', '8', '9', '8', ' ', null, null, //
      ]);
      expect(p.letters, {'K', 'A', 'L', 'I', 'D'});
    });
  });

  group('the cloud copy of the streak', () {
    test('the copy that opened a chit most recently wins', () {
      const phone = CloudProfile(dailyLast: '2026-12-01', dailyStreak: 3);
      const cloud = CloudProfile(dailyLast: '2026-11-30', dailyStreak: 9);
      expect(phone.merge(cloud).dailyStreak, 3);
      expect(cloud.merge(phone).dailyLast, '2026-12-01');
      const none = CloudProfile();
      expect(none.merge(cloud).dailyStreak, 9);
      expect(cloud.merge(none).dailyStreak, 9);
    });

    test('it is stored only once there is a streak, and read back safely', () {
      expect(const CloudProfile().toMap().containsKey('daily'), isFalse);
      const p = CloudProfile(dailyLast: '2026-12-01', dailyStreak: 4);
      final back = CloudProfile.fromMap(p.toMap());
      expect(back.dailyLast, '2026-12-01');
      expect(back.dailyStreak, 4);
      for (final bad in [
        {'last': 'tomorrow', 'streak': 3},
        {'last': 20261201, 'streak': 3},
        'nope',
      ]) {
        final m = CloudProfile.fromMap({'daily': bad});
        expect(m.dailyLast, isNull);
        expect(m.dailyStreak, 0);
      }
    });

    test('a merged profile restores the streak on this phone', () {
      prefs.applyProfile(
        name: 'Chandra',
        avatar: null,
        counters: const {'bestStreak': 6},
        badges: const {},
        seen: const [],
        history: const [],
        dailyLast: '2026-11-30',
        dailyStreak: 6,
      );
      expect(daily().streak(), 6);
      expect(daily().claim()!.streak, 7);
      expect(CloudProfile.fromPrefs(prefs).dailyStreak, 7);
    });
  });

  test('the daily check-in is taken once a day', () {
    expect(daily().takeCheckIn(), isTrue);
    expect(daily().takeCheckIn(), isFalse);
    nextDay();
    expect(daily().takeCheckIn(), isTrue);
  });
}
