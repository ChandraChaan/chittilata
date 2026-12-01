import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'app_config.dart';
import 'charades.dart';
import 'chat.dart';
import 'entitlement.dart';
import 'groups.dart';
import 'models.dart';

/// A user-facing error from the game server.
class GameException implements Exception {
  GameException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

/// Presence snapshot for one player.
class Presence {
  const Presence(this.lastSeen, this.state);
  final DateTime? lastSeen;
  final String state;
}

/// Everything the UI needs from the backend. Implemented by Firebase in
/// production and by an in-memory fake in widget tests.
abstract class GameRepository {
  String? get uid;
  Future<String> signIn();

  /// Server time minus local time, refined after every server call.
  Duration get clockOffset;

  /// Minimum and latest app builds, for forced and optional updates.
  Stream<AppConfig> watchAppConfig();

  /// This player's Premium entitlement (server-written, read-only here).
  Stream<Entitlement> watchEntitlement();

  /// Tells the server the app was opened today (an anonymous daily count;
  /// nothing about the player is stored). Called at most once a day.
  Future<void> checkIn(int build);

  /// Sends feedback to the developer. [kind] is 'idea', 'problem' or
  /// 'praise'. Write-only: it can't be read back from the app.
  Future<void> sendFeedback({
    required String kind,
    required String text,
    required int build,
  });

  /// This phone's push token, so the server can say "your turn".
  Future<void> savePushToken(String token);
  Future<void> deletePushToken();

  Stream<Room?> watchRoom(String roomId);
  Stream<Round?> watchRound(String roomId, String roundKey);
  Stream<Hand?> watchHand(String roomId);
  Stream<Map<String, Presence>> watchPresence(String roomId);
  Stream<bool> watchConnected(String roomId);
  Future<List<Round>> loadRounds(String roomId, int gameNo);
  Future<void> heartbeat(String roomId, {required bool foreground});

  /// Every member's latest quick-chat message (one per player).
  Stream<List<ChatEvent>> watchChat(String roomId);

  /// Sends a preset emoji, phrase, nudge or short text. [id] is random per
  /// message. Emojis, phrases and texts also land in the room's history.
  Future<void> sendChat(
    String roomId, {
    required String id,
    required ChatKind kind,
    required String code,
    String? to,
    String? text,
  });

  /// The room's chat history, oldest first (the last [limit] messages).
  Stream<List<ChatMessage>> watchMessages(String roomId, {int limit = 60});

  /// Files a report about a player (and optionally one of their messages)
  /// for the developer to review. Write-only: nobody can read reports back.
  Future<void> reportChat(
    String roomId, {
    required String target,
    required String targetName,
    String? messageId,
    String? text,
    required String reason,
  });

  /// Creates a room; [category] is the movie list it starts with
  /// (English titles when null).
  Future<({String roomId, String code})> createRoom(
    String name, {
    GameMode mode = GameMode.movie,
    String? avatar,
    String? groupId,
    Category? category,
  });

  // Movie Dumb Charades
  Stream<CharadesRound?> watchCharades(String roomId, String roundKey);
  Stream<CharadesCard?> watchMyCard(String roomId);
  Future<void> charadesGuess(String roomId, String roundKey, int option);
  Future<void> charadesReveal(String roomId, String roundKey);

  /// Joins (or opens) a public table for [mode]; returns its room id.
  Future<String> quickMatch(GameMode mode, String name, String? avatar);

  // Friend groups
  Stream<List<Group>> watchMyGroups();
  Stream<Group?> watchGroup(String groupId);
  Stream<Season> watchSeason(String groupId, String season);
  Future<String> createGroup(String name, String playerName, String? avatar);
  Future<String> joinGroup(String code, String playerName, String? avatar);
  Future<void> leaveGroup(String groupId);
  Future<({String roomId, String code})> joinRoom(
    String code,
    String name, {
    String? avatar,
  });
  Future<void> setReady(String roomId, bool ready);
  Future<void> updateSettings(String roomId, Map<String, Object?> patch);

  // King & Queen
  Future<void> updateKqSettings(String roomId, Map<String, Object?> patch);
  Stream<KqRound?> watchKqRound(String roomId, String roundKey);
  Stream<KqMyRole?> watchMyKqRole(String roomId);
  Future<List<KqRound>> loadKqRounds(String roomId, int gameNo);
  Future<KqRoleDef> kqPickChit(String roomId, String roundKey, String chitId);
  Future<void> kqAutoPick(String roomId, String roundKey);
  Future<void> kqGuess(
    String roomId,
    String roundKey,
    int turnId,
    String targetUid,
    String requestId,
  );
  Future<void> kqClaimTimeout(String roomId, String roundKey, int turnId);
  Future<void> kickPlayer(String roomId, String uid);

  /// Host only: asks whether [uid] is still there (a minute to answer).
  Future<void> warnPlayer(String roomId, String uid);

  /// A warned player says they are here.
  Future<void> respondToWarning(String roomId);

  /// Any member: removes a player whose warning ran out (server-checked).
  Future<void> enforceWarnings(String roomId);

  /// Host only: finishes the game (or closes a lobby) for everyone.
  Future<void> endGame(String roomId);

  /// A watcher takes a free seat in a running game (from the next round).
  Future<void> takeSeat(String roomId);

  /// Host only: ends a stalemate exchange; everyone picks a character chit.
  Future<void> endExchange(String roomId, String roundKey);

  /// Host only, in the lobby: adds a computer player.
  Future<void> addBot(String roomId);

  /// A spectator asks for [seat] (theirs, from another phone); null cancels.
  Future<void> claimSeat(String roomId, String? seat);

  /// Host only: answers a spectator's seat claim.
  Future<void> answerSeatClaim(String roomId, String spectator, bool approve);
  Future<void> leaveRoom(String roomId);
  Future<void> startGame(String roomId);
  Future<void> nextRound(String roomId);
  Future<void> passCard(
    String roomId,
    String roundKey,
    int turnId,
    String cardId,
    String requestId,
  );
  Future<void> claimTimeout(String roomId, String roundKey, int turnId);

  /// Picks a folded movie chit; returns the slip it revealed (yours only).
  Future<GameCard> pickChit(String roomId, String roundKey, String chitId);
  Future<void> autoPickChits(String roomId, String roundKey);

  /// Picks a folded character chit; returns the sealed character.
  Future<CharacterDef> pickCharacter(
    String roomId,
    String roundKey,
    String chitId,
  );
  Future<void> autoPickCharacters(String roomId, String roundKey);
  Future<void> revealRound(String roomId, String roundKey);
  Future<void> playAgain(String roomId);
  Future<void> tiebreakVote(String roomId, bool accept);
  Future<void> resolveTiebreakVote(String roomId);
}

class FirebaseGameRepository implements GameRepository {
  FirebaseGameRepository({
    FirebaseAuth? auth,
    FirebaseFirestore? db,
    FirebaseFunctions? functions,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _db = db ?? FirebaseFirestore.instance,
       _fn = functions ?? FirebaseFunctions.instanceFor(region: 'asia-south1');

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  final FirebaseFunctions _fn;
  Duration _offset = Duration.zero;
  int _bestRtt = 1 << 30;

  @override
  String? get uid => _auth.currentUser?.uid;

  @override
  Duration get clockOffset => _offset;

  @override
  Future<void> savePushToken(String token) async {
    final me = uid;
    if (me == null) return;
    await _db.doc('pushTokens/$me').set({
      'token': token,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> deletePushToken() async {
    final me = uid;
    if (me != null) await _db.doc('pushTokens/$me').delete();
  }

  @override
  Stream<AppConfig> watchAppConfig() => _db
      .doc('config/app')
      .snapshots()
      .map((d) => AppConfig.fromMap(d.data()))
      // Offline or unreadable: never lock anyone out because of it.
      .handleError((_) {});

  @override
  Stream<Entitlement> watchEntitlement() {
    final me = uid;
    if (me == null) return Stream.value(Entitlement.none);
    return _db.doc('entitlements/$me').snapshots().map((d) {
      final m = d.data();
      if (m == null) return Entitlement.none;
      final until = m['until'];
      return Entitlement.fromMap({
        ...m,
        'until': until is Timestamp ? until.toDate() : null,
      });
    });
  }

  @override
  Future<void> checkIn(int build) => _run('checkIn', {'build': build});

  @override
  Future<void> sendFeedback({
    required String kind,
    required String text,
    required int build,
  }) async {
    final t = text.trim();
    await _db.collection('feedback').add({
      'uid': uid,
      'kind': kind,
      'text': t.length > 500 ? t.substring(0, 500) : t,
      'build': build,
      'status': 'new',
      'at': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<String> signIn() async {
    final user = _auth.currentUser ?? (await _auth.signInAnonymously()).user!;
    unawaited(_call('ping', {}).catchError((_) => <String, dynamic>{}));
    return user.uid;
  }

  DocumentReference<Map<String, dynamic>> _room(String id) =>
      _db.collection('rooms').doc(id);

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, Object?> data,
  ) async {
    final sent = DateTime.now();
    try {
      final res = await _fn
          .httpsCallable(
            name,
            options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
          )
          .call<Map<String, dynamic>>(data);
      final got = DateTime.now();
      final out = Map<String, dynamic>.from(res.data);
      final serverNow = out['serverNow'];
      final rtt = got.difference(sent).inMilliseconds;
      // Keep the offset measured on the fastest round trip (least skew).
      if (serverNow is num && rtt <= _bestRtt + 150) {
        _bestRtt = min(_bestRtt, rtt);
        final mid = sent.millisecondsSinceEpoch + rtt ~/ 2;
        _offset = Duration(milliseconds: serverNow.toInt() - mid);
      }
      return out;
    } on FirebaseFunctionsException catch (e) {
      throw GameException(e.code, e.message ?? 'Something went wrong.');
    }
  }

  /// For calls whose result the app doesn't need. Awaiting here makes the
  /// returned future a real `Future<void>`: returning `_call(...)` directly
  /// from a `Future<void>` method hands out a `Future<Map>`, and a
  /// `.catchError((_) {})` on that throws "The error handler of
  /// Future.catchError must return a value of the future's type" whenever
  /// the call fails (the top crash in 2.0.0).
  Future<void> _run(String name, Map<String, Object?> data) async {
    await _call(name, data);
  }

  @override
  Stream<Room?> watchRoom(String roomId) => _room(
    roomId,
  ).snapshots().map((s) => s.exists ? Room.fromSnapshot(s) : null);

  @override
  Stream<bool> watchConnected(String roomId) => _room(
    roomId,
  ).snapshots(includeMetadataChanges: true).map((s) => !s.metadata.isFromCache);

  @override
  Stream<Round?> watchRound(String roomId, String roundKey) => _room(roomId)
      .collection('rounds')
      .doc(roundKey)
      .snapshots()
      .map((s) => s.exists ? Round.fromSnapshot(s) : null);

  @override
  Stream<Hand?> watchHand(String roomId) => _room(roomId)
      .collection('hands')
      .doc(uid)
      .snapshots()
      .map((s) => s.exists ? Hand.fromSnapshot(s) : null);

  @override
  Stream<Map<String, Presence>> watchPresence(String roomId) => _room(roomId)
      .collection('presence')
      .snapshots()
      .map(
        (q) => {
          for (final d in q.docs)
            d.id: Presence(
              (d.data()['lastSeen'] as Timestamp?)?.toDate(),
              d.data()['state'] as String? ?? 'foreground',
            ),
        },
      );

  @override
  Future<List<Round>> loadRounds(String roomId, int gameNo) async {
    final q = await _room(
      roomId,
    ).collection('rounds').where('gameNo', isEqualTo: gameNo).get();
    final rounds = q.docs.map((d) => Round.fromMap(d.id, d.data())).toList()
      ..sort((a, b) => a.roundNo.compareTo(b.roundNo));
    return rounds;
  }

  @override
  Future<void> heartbeat(String roomId, {required bool foreground}) =>
      _room(roomId).collection('presence').doc(uid).set({
        'lastSeen': FieldValue.serverTimestamp(),
        'state': foreground ? 'foreground' : 'background',
      });

  @override
  Stream<List<ChatEvent>> watchChat(String roomId) => _room(roomId)
      .collection('chat')
      .snapshots()
      .map(
        (q) => [
          for (final d in q.docs)
            // A local write's server time is still null: use local time.
            ?ChatEvent.fromMap(
              d.id,
              d.data(),
              (d.data()['at'] as Timestamp?)?.toDate() ?? DateTime.now(),
            ),
        ],
      );

  @override
  Future<void> sendChat(
    String roomId, {
    required String id,
    required ChatKind kind,
    required String code,
    String? to,
    String? text,
  }) {
    final latest = {
      'id': id,
      'kind': kind.name,
      'code': code,
      'to': to,
      'at': FieldValue.serverTimestamp(),
      if (kind == ChatKind.text) 'text': text,
    };
    final mine = _room(roomId).collection('chat').doc(uid);
    if (kind == ChatKind.nudge) return mine.set(latest);
    // History rides along in the same batch: the rules accept a message
    // only together with the throttled "latest" document.
    final batch = _db.batch()
      ..set(mine, latest)
      ..set(_room(roomId).collection('messages').doc(id), {
        'uid': uid,
        'kind': kind.name,
        'code': code,
        'at': FieldValue.serverTimestamp(),
        if (kind == ChatKind.text) 'text': text,
      });
    return batch.commit();
  }

  @override
  Future<void> reportChat(
    String roomId, {
    required String target,
    required String targetName,
    String? messageId,
    String? text,
    required String reason,
  }) {
    String cap(String v, int n) => v.length > n ? v.substring(0, n) : v;
    return _db.collection('reports').add({
      'reporter': uid,
      'roomId': roomId,
      'target': target,
      'targetName': cap(targetName, 40),
      'messageId': messageId,
      'text': text == null ? null : cap(text, 200),
      'reason': cap(reason, 40),
      'at': FieldValue.serverTimestamp(),
    });
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String roomId, {int limit = 60}) =>
      _room(roomId)
          .collection('messages')
          .orderBy('at', descending: true)
          .limit(limit)
          .snapshots()
          .map(
            (q) => [
              for (final d in q.docs.reversed)
                ?ChatMessage.fromMap(
                  d.id,
                  d.data(),
                  (d.data()['at'] as Timestamp?)?.toDate() ?? DateTime.now(),
                ),
            ],
          );

  @override
  Future<({String roomId, String code})> createRoom(
    String name, {
    GameMode mode = GameMode.movie,
    String? avatar,
    String? groupId,
    Category? category,
  }) async {
    final r = await _call('createRoom', {
      'name': name,
      'mode': mode.name,
      'avatar': avatar,
      'groupId': ?groupId,
      'category': ?category?.name,
    });
    return (roomId: r['roomId'] as String, code: r['code'] as String);
  }

  @override
  Future<void> updateKqSettings(String roomId, Map<String, Object?> patch) =>
      _run('updateSettings', {'roomId': roomId, 'kqSettings': patch});

  @override
  Stream<KqRound?> watchKqRound(String roomId, String roundKey) => _room(roomId)
      .collection('kqRounds')
      .doc(roundKey)
      .snapshots()
      .map((s) => s.exists ? KqRound.fromMap(s.id, s.data()!) : null);

  @override
  Stream<KqMyRole?> watchMyKqRole(String roomId) => _room(roomId)
      .collection('kqRoles')
      .doc(uid)
      .snapshots()
      .map((s) => s.exists ? KqMyRole.fromMap(s.data()!) : null);

  @override
  Future<List<KqRound>> loadKqRounds(String roomId, int gameNo) async {
    final q = await _room(
      roomId,
    ).collection('kqRounds').where('gameNo', isEqualTo: gameNo).get();
    return q.docs.map((d) => KqRound.fromMap(d.id, d.data())).toList()
      ..sort((a, b) => a.roundNo.compareTo(b.roundNo));
  }

  @override
  Future<KqRoleDef> kqPickChit(
    String roomId,
    String roundKey,
    String chitId,
  ) async {
    final r = await _call('kqPickChit', {
      'roomId': roomId,
      'roundKey': roundKey,
      'chitId': chitId,
    });
    final role = r['role'] as Map;
    return KqRoleDef(
      key: '${role['index']}',
      name: role['name'] as String,
      points: (role['points'] as num).toInt(),
      core: false,
    );
  }

  @override
  Future<void> kqAutoPick(String roomId, String roundKey) =>
      _run('kqAutoPick', {'roomId': roomId, 'roundKey': roundKey});

  @override
  Future<void> kqGuess(
    String roomId,
    String roundKey,
    int turnId,
    String targetUid,
    String requestId,
  ) => _run('kqGuess', {
    'roomId': roomId,
    'roundKey': roundKey,
    'turnId': turnId,
    'targetUid': targetUid,
    'requestId': requestId,
  });

  @override
  Future<void> kqClaimTimeout(String roomId, String roundKey, int turnId) =>
      _run('kqClaimTimeout', {
        'roomId': roomId,
        'roundKey': roundKey,
        'turnId': turnId,
      });

  @override
  Future<({String roomId, String code})> joinRoom(
    String code,
    String name, {
    String? avatar,
  }) async {
    final r = await _call('joinRoom', {
      'code': code,
      'name': name,
      'avatar': avatar,
    });
    return (roomId: r['roomId'] as String, code: r['code'] as String);
  }

  @override
  Future<void> setReady(String roomId, bool ready) =>
      _run('setReady', {'roomId': roomId, 'ready': ready});

  @override
  Future<void> updateSettings(String roomId, Map<String, Object?> patch) =>
      _run('updateSettings', {'roomId': roomId, 'settings': patch});

  @override
  Future<void> kickPlayer(String roomId, String uid) =>
      _run('kickPlayer', {'roomId': roomId, 'uid': uid});

  @override
  Future<void> warnPlayer(String roomId, String uid) =>
      _run('warnPlayer', {'roomId': roomId, 'uid': uid});

  @override
  Future<void> respondToWarning(String roomId) =>
      _run('respondToWarning', {'roomId': roomId});

  @override
  Future<void> enforceWarnings(String roomId) =>
      _run('enforceWarnings', {'roomId': roomId});

  @override
  Future<void> endGame(String roomId) => _run('endGame', {'roomId': roomId});

  @override
  Future<void> takeSeat(String roomId) => _run('takeSeat', {'roomId': roomId});

  @override
  Future<void> endExchange(String roomId, String roundKey) =>
      _run('endExchange', {'roomId': roomId, 'roundKey': roundKey});

  @override
  Future<void> addBot(String roomId) => _run('addBot', {'roomId': roomId});

  @override
  Stream<CharadesRound?> watchCharades(String roomId, String roundKey) =>
      _room(roomId)
          .collection('charades')
          .doc(roundKey)
          .snapshots()
          .map((s) => s.exists ? CharadesRound.fromMap(s.id, s.data()!) : null);

  @override
  Stream<CharadesCard?> watchMyCard(String roomId) => _room(roomId)
      .collection('cards')
      .doc(uid)
      .snapshots()
      .map(
        (s) => s.exists
            ? CharadesCard(
                s.data()!['roundKey'] as String,
                s.data()!['movie'] as String,
              )
            : null,
      );

  @override
  Future<void> charadesGuess(String roomId, String roundKey, int option) =>
      _run('charadesGuess', {
        'roomId': roomId,
        'roundKey': roundKey,
        'option': option,
      });

  @override
  Future<void> charadesReveal(String roomId, String roundKey) =>
      _run('charadesReveal', {'roomId': roomId, 'roundKey': roundKey});

  @override
  Future<String> quickMatch(GameMode mode, String name, String? avatar) async {
    final r = await _call('quickMatch', {
      'mode': mode.name,
      'name': name,
      'avatar': avatar,
    });
    return r['roomId'] as String;
  }

  @override
  Stream<List<Group>> watchMyGroups() => _db
      .collection('groups')
      .where('memberUids', arrayContains: uid)
      .snapshots()
      .map((q) => q.docs.map(Group.fromSnapshot).toList());

  @override
  Stream<Group?> watchGroup(String groupId) => _db
      .doc('groups/$groupId')
      .snapshots()
      .map((s) => s.exists ? Group.fromSnapshot(s) : null);

  @override
  Stream<Season> watchSeason(String groupId, String season) => _db
      .doc('groups/$groupId/seasons/$season')
      .snapshots()
      .map((s) => Season.fromMap(season, s.data()));

  @override
  Future<String> createGroup(
    String name,
    String playerName,
    String? avatar,
  ) async {
    final r = await _call('createGroup', {
      'name': name,
      'playerName': playerName,
      'avatar': avatar,
    });
    return r['groupId'] as String;
  }

  @override
  Future<String> joinGroup(
    String code,
    String playerName,
    String? avatar,
  ) async {
    final r = await _call('joinGroup', {
      'code': code,
      'playerName': playerName,
      'avatar': avatar,
    });
    return r['groupId'] as String;
  }

  @override
  Future<void> leaveGroup(String groupId) =>
      _run('leaveGroup', {'groupId': groupId});

  @override
  Future<void> claimSeat(String roomId, String? seat) =>
      _run('claimSeat', {'roomId': roomId, 'seat': seat});

  @override
  Future<void> answerSeatClaim(String roomId, String spectator, bool approve) =>
      _run('answerSeatClaim', {
        'roomId': roomId,
        'spectator': spectator,
        'approve': approve,
      });

  @override
  Future<void> leaveRoom(String roomId) =>
      _run('leaveRoom', {'roomId': roomId});

  @override
  Future<void> startGame(String roomId) =>
      _run('startGame', {'roomId': roomId});

  @override
  Future<void> nextRound(String roomId) =>
      _run('nextRound', {'roomId': roomId});

  @override
  Future<void> passCard(
    String roomId,
    String roundKey,
    int turnId,
    String cardId,
    String requestId,
  ) => _run('passCard', {
    'roomId': roomId,
    'roundKey': roundKey,
    'turnId': turnId,
    'cardId': cardId,
    'requestId': requestId,
  });

  @override
  Future<void> claimTimeout(String roomId, String roundKey, int turnId) => _run(
    'claimTimeout',
    {'roomId': roomId, 'roundKey': roundKey, 'turnId': turnId},
  );

  @override
  Future<GameCard> pickChit(
    String roomId,
    String roundKey,
    String chitId,
  ) async {
    final r = await _call('pickChit', {
      'roomId': roomId,
      'roundKey': roundKey,
      'chitId': chitId,
    });
    return GameCard.fromMap(r['card']);
  }

  @override
  Future<void> autoPickChits(String roomId, String roundKey) =>
      _run('autoPickChits', {'roomId': roomId, 'roundKey': roundKey});

  @override
  Future<CharacterDef> pickCharacter(
    String roomId,
    String roundKey,
    String chitId,
  ) async {
    final r = await _call('pickCharacter', {
      'roomId': roomId,
      'roundKey': roundKey,
      'chitId': chitId,
    });
    return CharacterDef.fromMap(r['character']);
  }

  @override
  Future<void> autoPickCharacters(String roomId, String roundKey) =>
      _run('autoPickCharacters', {'roomId': roomId, 'roundKey': roundKey});

  @override
  Future<void> revealRound(String roomId, String roundKey) =>
      _run('revealRound', {'roomId': roomId, 'roundKey': roundKey});

  @override
  Future<void> playAgain(String roomId) =>
      _run('playAgain', {'roomId': roomId});

  @override
  Future<void> tiebreakVote(String roomId, bool accept) =>
      _run('tiebreakVote', {'roomId': roomId, 'accept': accept});

  @override
  Future<void> resolveTiebreakVote(String roomId) =>
      _run('resolveTiebreakVote', {'roomId': roomId});
}
