import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/entitlement.dart';
import 'preferences.dart';

/// What Premium adds, shown on the Premium screen. The first two already
/// work for anyone whose entitlement is active.
const premiumPerks = [
  ('✨', 'Double daily XP', 'Every daily chit is worth twice as much.'),
  ('🛡️', 'Streak shield', 'Miss a day and your streak survives, once a week.'),
  ('👑', 'Premium crown', 'A gold crown on your profile.'),
  ('💛', 'Support ChitPlay', 'Help keep the game free of ads for everyone.'),
];

/// Whether this player has Premium. The server's `entitlements/{uid}` is
/// the source of truth; the last answer is kept on the phone so Premium
/// holds while offline. Buying Premium is not in the app yet: today an
/// entitlement can only be granted from the owner console.
class Premium extends ChangeNotifier {
  Premium(this._prefs, this._watch, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      _current = Entitlement(
        premium: _prefs.premiumCached,
        until: _prefs.premiumUntilCached,
      );

  final Preferences _prefs;
  final Stream<Entitlement> Function() _watch;
  final DateTime Function() _now;
  StreamSubscription<Entitlement>? _sub;
  Entitlement _current;

  bool get active => _current.activeAt(_now());
  DateTime? get until => _current.until;
  String? get source => _current.source;

  /// Starts (or, after a different player signed in, restarts) listening.
  void start() {
    _sub?.cancel();
    _sub = _watch().listen(_apply, onError: (_) {});
  }

  /// A different player id: forget the old answer and ask again.
  Future<void> restart() async {
    _apply(Entitlement.none);
    start();
  }

  void _apply(Entitlement e) {
    _current = e;
    _prefs.cachePremium(premium: e.premium, until: e.until);
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
