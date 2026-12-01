/// What a player is entitled to, from `entitlements/{uid}` in Firestore.
/// Only the server writes it (an admin grant today, Google Play purchases
/// later); the player can read their own.
class Entitlement {
  const Entitlement({this.premium = false, this.until, this.source});

  final bool premium;

  /// When Premium ends; null means it has no end date.
  final DateTime? until;

  /// Where it came from: 'admin' or, later, 'play'.
  final String? source;

  static const none = Entitlement();

  bool activeAt(DateTime now) =>
      premium && (until == null || until!.isAfter(now));

  /// [m] with `until` already converted to a [DateTime] (or milliseconds).
  factory Entitlement.fromMap(Map<String, dynamic>? m) {
    if (m == null) return none;
    final until = m['until'];
    final source = m['source'];
    return Entitlement(
      premium: m['premium'] == true,
      until: until is DateTime
          ? until
          : until is num
          ? DateTime.fromMillisecondsSinceEpoch(until.toInt())
          : null,
      source: source is String ? source : null,
    );
  }
}
