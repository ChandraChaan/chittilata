import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'entitlement.dart';

/// A user-facing error from the owner console.
class AdminException implements Exception {
  AdminException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

/// One day of anonymous totals.
class DayCount {
  const DayCount({
    required this.day,
    this.active = 0,
    this.verified = 0,
    this.rooms = 0,
    this.games = 0,
    this.players = 0,
  });
  final String day;

  /// Phones that opened the app.
  final int active;

  /// Of those, the ones that proved they run the real app from Google
  /// Play (a valid App Check token).
  final int verified;
  final int rooms;
  final int games;

  /// People in the games that finished.
  final int players;
}

class AdminOverview {
  const AdminOverview({
    this.users = 0,
    this.pushTokens = 0,
    this.groups = 0,
    this.lobbies = 0,
    this.playing = 0,
    this.reportsOpen = 0,
    this.feedbackNew = 0,
    this.premium = 0,
    this.days = const [],
  });

  /// Players signed in with Google.
  final int users;

  /// Phones with notifications on.
  final int pushTokens;
  final int groups;
  final int lobbies;
  final int playing;
  final int reportsOpen;
  final int feedbackNew;
  final int premium;

  /// Newest first.
  final List<DayCount> days;

  factory AdminOverview.fromMap(Map<String, dynamic> m) {
    int n(Object? v) => v is num ? v.toInt() : 0;
    return AdminOverview(
      users: n(m['users']),
      pushTokens: n(m['pushTokens']),
      groups: n(m['groups']),
      lobbies: n(m['lobbies']),
      playing: n(m['playing']),
      reportsOpen: n(m['reportsOpen']),
      feedbackNew: n(m['feedbackNew']),
      premium: n(m['premium']),
      days: [
        for (final d in (m['days'] as List? ?? const []).whereType<Map>())
          DayCount(
            day: '${d['day']}',
            active: n(d['active']),
            verified: n(d['verified']),
            rooms: n(d['rooms']),
            games: n(d['games']),
            players: n(d['players']),
          ),
      ],
    );
  }
}

class AdminPlayer {
  const AdminPlayer({
    required this.uid,
    this.name,
    this.avatar,
    this.email,
    this.guest = false,
    this.xp = 0,
    this.games = 0,
    this.streak = 0,
    this.bestStreak = 0,
    this.hasPush = false,
    this.lastSeen,
    this.entitlement = Entitlement.none,
  });
  final String uid;
  final String? name;
  final String? avatar;
  final String? email;
  final bool guest;
  final int xp;
  final int games;
  final int streak;
  final int bestStreak;
  final bool hasPush;
  final DateTime? lastSeen;
  final Entitlement entitlement;

  factory AdminPlayer.fromMap(Map<String, dynamic> m) {
    int n(Object? v) => v is num ? v.toInt() : 0;
    String? s(Object? v) => v is String && v.isNotEmpty ? v : null;
    final updated = m['updatedAt'];
    final ent = m['entitlement'];
    return AdminPlayer(
      uid: '${m['uid']}',
      name: s(m['name']) ?? s(m['googleName']),
      avatar: s(m['avatar']),
      email: s(m['email']),
      guest: m['guest'] == true,
      xp: n(m['xp']),
      games: n(m['games']),
      streak: n(m['streak']),
      bestStreak: n(m['bestStreak']),
      hasPush: m['hasPush'] == true,
      lastSeen: updated is num
          ? DateTime.fromMillisecondsSinceEpoch(updated.toInt())
          : null,
      entitlement: ent is Map
          ? Entitlement.fromMap(Map<String, dynamic>.from(ent))
          : Entitlement.none,
    );
  }
}

/// A chat report or a piece of feedback, for the console's inbox.
class InboxItem {
  const InboxItem({
    required this.id,
    required this.isReport,
    required this.title,
    required this.text,
    required this.from,
    this.about,
    this.at,
    this.status = 'new',
    this.note,
  });
  final String id;
  final bool isReport;

  /// The report's reason, or the kind of feedback.
  final String title;
  final String text;

  /// Who sent it (a player ID).
  final String from;

  /// For a report: the player it is about.
  final String? about;
  final DateTime? at;

  /// 'new', 'seen' or 'done'.
  final String status;
  final String? note;

  bool get open => status != 'done';
}

class Campaign {
  const Campaign({
    required this.title,
    required this.body,
    required this.toAll,
    this.reach = 0,
    this.status = 'sent',
    this.at,
  });
  final String title;
  final String body;
  final bool toAll;
  final int reach;
  final String status;
  final DateTime? at;
}

/// The settings an admin can change (`config/app`).
class AdminConfig {
  const AdminConfig({
    this.minBuild = 0,
    this.latestBuild = 0,
    this.message = '',
    this.updateUrl = '',
    this.announcement = '',
    this.premium = false,
    this.dailyPush = true,
    this.enforceAppCheck = false,
  });
  final int minBuild;
  final int latestBuild;
  final String message;
  final String updateUrl;
  final String announcement;
  final bool premium;
  final bool dailyPush;

  /// Game calls must come from the real app (App Check). Phones on builds
  /// that don't send a token are told to update.
  final bool enforceAppCheck;

  factory AdminConfig.fromMap(Map<String, dynamic>? m) {
    int n(Object? v) => v is num ? v.toInt() : 0;
    String s(Object? v) => v is String ? v : '';
    return AdminConfig(
      minBuild: n(m?['minBuild']),
      latestBuild: n(m?['latestBuild']),
      message: s(m?['message']),
      updateUrl: s(m?['updateUrl']),
      announcement: s(m?['announcement']),
      premium: m?['premium'] == true,
      dailyPush: m?['dailyPush'] != false,
      enforceAppCheck: m?['enforceAppCheck'] == true,
    );
  }

  Map<String, Object?> toMap() => {
    'minBuild': minBuild,
    'latestBuild': latestBuild,
    'message': message,
    'updateUrl': updateUrl,
    'announcement': announcement,
    'premium': premium,
    'dailyPush': dailyPush,
    'enforceAppCheck': enforceAppCheck,
  };
}

/// Everything the owner console does. Firebase in production, an in-memory
/// fake in tests. Every call is checked again on the server: the security
/// rules and the admin functions are what keep non-admins out, not the
/// hidden entry point.
abstract class AdminBackend {
  /// This phone's player ID (shown so it can be added to the admins list).
  String? get uid;

  /// Whether the signed-in player is an admin (asks the server afresh).
  Future<bool> isAdmin();

  Future<AdminOverview> overview();
  Future<List<AdminPlayer>> recentPlayers();

  /// By player ID or Google email; null when nobody matches.
  Future<AdminPlayer?> findPlayer(String query);

  /// [days] null means no end date.
  Future<void> setPremium(
    String uid, {
    int? days,
    bool revoke = false,
    String? note,
  });

  /// Chat reports and feedback, newest first.
  Stream<List<InboxItem>> watchInbox();
  Future<void> setInboxStatus(InboxItem item, String status, {String? note});

  /// Sends to everyone, or to one player when [uid] is set. With [dryRun]
  /// nothing is sent. Returns how many phones it reaches.
  Future<int> sendPush({
    required String title,
    required String body,
    String? uid,
    bool dryRun = false,
    bool force = false,
  });
  Stream<List<Campaign>> watchCampaigns();

  Future<AdminConfig> loadConfig();
  Future<void> saveConfig(AdminConfig config);
}

class FirebaseAdminBackend implements AdminBackend {
  FirebaseAdminBackend({
    FirebaseAuth? auth,
    FirebaseFirestore? db,
    FirebaseFunctions? functions,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _db = db ?? FirebaseFirestore.instance,
       _fn = functions ?? FirebaseFunctions.instanceFor(region: 'asia-south1');

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  final FirebaseFunctions _fn;

  @override
  String? get uid => _auth.currentUser?.uid;

  @override
  Future<bool> isAdmin() async {
    final user = _auth.currentUser;
    if (user == null || user.isAnonymous) return false;
    try {
      // Refreshed, so a claim granted a minute ago counts.
      final token = await user.getIdTokenResult(true);
      if (token.claims?['admin'] == true) return true;
      return (await _db.doc('admins/${user.uid}').get()).exists;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> _call(
    String name, [
    Map<String, Object?> data = const {},
  ]) async {
    try {
      final res = await _fn
          .httpsCallable(
            name,
            options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
          )
          .call<Map<String, dynamic>>(data);
      return Map<String, dynamic>.from(res.data);
    } on FirebaseFunctionsException catch (e) {
      throw AdminException(
        e.code,
        e.code == 'unavailable' || e.code == 'deadline-exceeded'
            ? 'No internet. Try again when online.'
            : (e.message ?? 'Something went wrong. Please try again.'),
      );
    }
  }

  @override
  Future<AdminOverview> overview() async =>
      AdminOverview.fromMap(await _call('adminOverview'));

  @override
  Future<List<AdminPlayer>> recentPlayers() async {
    final res = await _call('adminRecentPlayers');
    return [
      for (final p in (res['players'] as List? ?? const []).whereType<Map>())
        AdminPlayer.fromMap(Map<String, dynamic>.from(p)),
    ];
  }

  @override
  Future<AdminPlayer?> findPlayer(String query) async {
    final res = await _call('adminFindPlayer', {'query': query});
    final p = res['player'];
    if (res['found'] != true || p is! Map) return null;
    return AdminPlayer.fromMap(Map<String, dynamic>.from(p));
  }

  @override
  Future<void> setPremium(
    String uid, {
    int? days,
    bool revoke = false,
    String? note,
  }) async {
    await _call('adminSetPremium', {
      'uid': uid,
      'days': days,
      'revoke': revoke,
      'note': note,
    });
  }

  static DateTime? _time(Object? v) => v is Timestamp ? v.toDate() : null;
  static String _str(Object? v) => v is String ? v : '';

  @override
  Stream<List<InboxItem>> watchInbox() {
    List<InboxItem> items(QuerySnapshot<Map<String, dynamic>> q, bool report) =>
        [
          for (final d in q.docs)
            InboxItem(
              id: d.id,
              isReport: report,
              title: report ? _str(d.data()['reason']) : _str(d.data()['kind']),
              text: _str(d.data()['text']),
              from: _str(d.data()[report ? 'reporter' : 'uid']),
              about: report
                  ? '${_str(d.data()['targetName'])} '
                        '(${_str(d.data()['target'])})'
                  : null,
              at: _time(d.data()['at']),
              status: _str(d.data()['status']).isEmpty
                  ? 'new'
                  : _str(d.data()['status']),
              note: d.data()['note'] as String?,
            ),
        ];
    final reports = _db
        .collection('reports')
        .orderBy('at', descending: true)
        .limit(100)
        .snapshots()
        .map((q) => items(q, true));
    final feedback = _db
        .collection('feedback')
        .orderBy('at', descending: true)
        .limit(100)
        .snapshots()
        .map((q) => items(q, false));
    // Both lists, merged newest first, updated when either changes.
    var r = const <InboxItem>[];
    var f = const <InboxItem>[];
    List<InboxItem> merged() => [...r, ...f]
      ..sort((a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0)));
    return Stream.multi((out) {
      final subs = [
        reports.listen((v) {
          r = v;
          out.add(merged());
        }, onError: out.addError),
        feedback.listen((v) {
          f = v;
          out.add(merged());
        }, onError: out.addError),
      ];
      out.onCancel = () async {
        for (final s in subs) {
          await s.cancel();
        }
      };
    });
  }

  @override
  Future<void> setInboxStatus(InboxItem item, String status, {String? note}) =>
      _db.doc('${item.isReport ? 'reports' : 'feedback'}/${item.id}').update({
        'status': status,
        'note': ?note,
      });

  @override
  Future<int> sendPush({
    required String title,
    required String body,
    String? uid,
    bool dryRun = false,
    bool force = false,
  }) async {
    final res = await _call('adminSendPush', {
      'title': title,
      'body': body,
      'uid': uid,
      'dryRun': dryRun,
      'force': force,
    });
    final reach = res['reach'];
    return reach is num ? reach.toInt() : 0;
  }

  @override
  Stream<List<Campaign>> watchCampaigns() => _db
      .collection('campaigns')
      .orderBy('at', descending: true)
      .limit(30)
      .snapshots()
      .map(
        (q) => [
          for (final d in q.docs)
            Campaign(
              title: _str(d.data()['title']),
              body: _str(d.data()['body']),
              toAll: (d.data()['audience'] as Map?)?['type'] != 'user',
              reach: (d.data()['reach'] as num?)?.toInt() ?? 0,
              status: _str(d.data()['status']),
              at: _time(d.data()['at']),
            ),
        ],
      );

  @override
  Future<AdminConfig> loadConfig() async =>
      AdminConfig.fromMap((await _db.doc('config/app').get()).data());

  @override
  Future<void> saveConfig(AdminConfig config) async {
    await _call('adminSetConfig', config.toMap());
  }
}
