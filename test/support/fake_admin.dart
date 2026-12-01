import 'dart:async';

import 'package:chittilata/data/admin.dart';
import 'package:chittilata/data/entitlement.dart';

/// An in-memory owner console for widget tests.
class FakeAdminBackend implements AdminBackend {
  FakeAdminBackend({this.admin = true});

  /// Whether the signed-in player is an admin.
  bool admin;
  final calls = <String>[];
  AdminException? failNext;

  @override
  String? get uid => 'me';

  @override
  Future<bool> isAdmin() async {
    calls.add('isAdmin');
    return admin;
  }

  void _maybeFail() {
    final f = failNext;
    failNext = null;
    if (f != null) throw f;
  }

  AdminOverview stats = const AdminOverview(
    users: 12,
    pushTokens: 30,
    groups: 4,
    lobbies: 2,
    playing: 3,
    reportsOpen: 1,
    feedbackNew: 5,
    premium: 2,
    days: [
      DayCount(
        day: '2026-12-01',
        active: 41,
        verified: 37,
        rooms: 9,
        games: 7,
        players: 25,
      ),
      DayCount(
        day: '2026-11-30',
        active: 28,
        verified: 20,
        rooms: 5,
        games: 4,
        players: 15,
      ),
    ],
  );

  @override
  Future<AdminOverview> overview() async {
    calls.add('overview');
    _maybeFail();
    return stats;
  }

  final players = <AdminPlayer>[
    const AdminPlayer(
      uid: 'vasavi-uid',
      name: 'Vasavi',
      avatar: '🦚',
      email: 'vasavi@example.com',
      xp: 900,
      games: 14,
      streak: 6,
      bestStreak: 11,
      hasPush: true,
    ),
  ];

  @override
  Future<List<AdminPlayer>> recentPlayers() async => players;

  @override
  Future<AdminPlayer?> findPlayer(String query) async {
    calls.add('find:$query');
    _maybeFail();
    return players
        .where((p) => p.uid == query || p.email == query.toLowerCase())
        .firstOrNull;
  }

  @override
  Future<void> setPremium(
    String uid, {
    int? days,
    bool revoke = false,
    String? note,
  }) async {
    calls.add(revoke ? 'premium:$uid:revoke' : 'premium:$uid:$days');
    _maybeFail();
    final i = players.indexWhere((p) => p.uid == uid);
    if (i < 0) return;
    final p = players[i];
    players[i] = AdminPlayer(
      uid: p.uid,
      name: p.name,
      avatar: p.avatar,
      email: p.email,
      xp: p.xp,
      games: p.games,
      streak: p.streak,
      bestStreak: p.bestStreak,
      hasPush: p.hasPush,
      entitlement: Entitlement(premium: !revoke, source: 'admin'),
    );
  }

  final inbox = StreamController<List<InboxItem>>.broadcast();
  List<InboxItem> items = [
    InboxItem(
      id: 'r1',
      isReport: true,
      title: 'abusive',
      text: 'something rude',
      from: 'alice-uid',
      about: 'Bob (bob-uid)',
      at: DateTime(2026, 12, 1, 10),
    ),
    InboxItem(
      id: 'f1',
      isReport: false,
      title: 'idea',
      text: 'Please add a Hindi movie list',
      from: 'carol-uid',
      at: DateTime(2026, 12, 1, 9),
    ),
  ];

  @override
  Stream<List<InboxItem>> watchInbox() async* {
    yield items;
    yield* inbox.stream;
  }

  @override
  Future<void> setInboxStatus(
    InboxItem item,
    String status, {
    String? note,
  }) async {
    calls.add('inbox:${item.id}:$status');
    items = [
      for (final i in items)
        i.id == item.id
            ? InboxItem(
                id: i.id,
                isReport: i.isReport,
                title: i.title,
                text: i.text,
                from: i.from,
                about: i.about,
                at: i.at,
                status: status,
              )
            : i,
    ];
    inbox.add(items);
  }

  /// When true, a real broadcast is refused like at night in India.
  bool night = false;
  final sent = <({String title, String body, String? uid, bool force})>[];

  @override
  Future<int> sendPush({
    required String title,
    required String body,
    String? uid,
    bool dryRun = false,
    bool force = false,
  }) async {
    calls.add(
      'push:${dryRun
          ? 'dry'
          : force
          ? 'force'
          : 'send'}',
    );
    _maybeFail();
    if (dryRun) return 30;
    if (night && uid == null && !force) {
      throw AdminException(
        'failed-precondition',
        'It\'s night in India (9 PM to 7 AM). Send anyway?',
      );
    }
    sent.add((title: title, body: body, uid: uid, force: force));
    return uid == null ? 30 : 1;
  }

  @override
  Stream<List<Campaign>> watchCampaigns() => Stream.value([
    Campaign(
      title: 'Diwali tables',
      body: 'Play tonight with the festival theme',
      toAll: true,
      reach: 28,
      at: DateTime(2026, 11, 8, 18),
    ),
  ]);

  AdminConfig config = const AdminConfig(minBuild: 10, latestBuild: 13);

  @override
  Future<AdminConfig> loadConfig() async => config;

  @override
  Future<void> saveConfig(AdminConfig c) async {
    calls.add('saveConfig');
    _maybeFail();
    config = c;
  }
}
