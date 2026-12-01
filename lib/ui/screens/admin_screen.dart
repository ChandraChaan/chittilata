import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/services/app_updater.dart';
import '../../core/theme/app_theme.dart';
import '../../data/admin.dart';
import '../widgets/account_panel.dart';
import '../widgets/common.dart';
import '../widgets/polish.dart';

/// The owner console: numbers, players, notifications, the inbox of
/// reports and feedback, and app settings.
///
/// It opens from a hidden gesture (seven taps on the version line in
/// Settings), but hiding it is only a convenience. What keeps everyone else
/// out is on the server: firestore.rules and the admin functions check the
/// caller on every read and every action.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  Future<bool>? _check;
  String? _checkedFor;

  @override
  Widget build(BuildContext context) {
    final s = Services.of(context);
    final admin = s.admin;
    final account = s.account;
    if (admin == null || account == null) {
      return const _Page(
        title: 'Owner console',
        child: _Message('The owner console is not available in this build.'),
      );
    }
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) {
        if (!account.signedIn) {
          return _Page(
            title: 'Owner console',
            child: _Message(
              'Sign in with the Google account that is an admin.',
              action: BigButton(
                label: 'Sign in with Google',
                icon: Icons.login_rounded,
                busy: account.busy,
                onPressed: account.busy
                    ? null
                    : () => signInWithGoogle(context),
              ),
            ),
          );
        }
        // Ask again whenever a different player signs in.
        if (_check == null || _checkedFor != admin.uid) {
          _checkedFor = admin.uid;
          _check = admin.isAdmin();
        }
        return FutureBuilder<bool>(
          future: _check,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const _Page(
                title: 'Owner console',
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snap.data != true) {
              return _Page(
                title: 'Owner console',
                child: _NotAdmin(
                  uid: admin.uid ?? '',
                  email: account.google?.email,
                  onRetry: () => setState(() {
                    _check = admin.isAdmin();
                  }),
                ),
              );
            }
            return _Dashboard(admin: admin);
          },
        );
      },
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    extendBodyBehindAppBar: true,
    body: GameBackground(child: SafeArea(child: child)),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.muted, height: 1.4),
          ),
          if (action != null) ...[const SizedBox(height: Space.lg), action!],
        ],
      ),
    ),
  );
}

void _copy(BuildContext context, String text, String what) {
  Clipboard.setData(ClipboardData(text: text));
  showGameSnack(context, '$what copied');
}

class _NotAdmin extends StatelessWidget {
  const _NotAdmin({required this.uid, this.email, required this.onRetry});
  final String uid;
  final String? email;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListView(
      padding: const EdgeInsets.all(Space.xl),
      children: [
        Text(
          'This account is not an admin',
          textAlign: TextAlign.center,
          style: context.text.titleLarge,
        ),
        const SizedBox(height: Space.sm),
        Text(
          '${email ?? 'This Google account'} has no admin access. The app\'s '
          'owner can grant it with functions/scripts/set-admin.mjs, or by '
          'adding this player ID to the admins list in the Firebase console.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, height: 1.4),
        ),
        const SizedBox(height: Space.lg),
        Panel(
          child: Column(
            children: [
              Text('Player ID', style: TextStyle(color: c.muted)),
              const SizedBox(height: Space.xs),
              SelectableText(
                uid,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              TextButton.icon(
                onPressed: () => _copy(context, uid, 'Player ID'),
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy'),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        BigButton(
          label: 'Check again',
          icon: Icons.refresh_rounded,
          onPressed: onRetry,
        ),
      ],
    );
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.admin});
  final AdminBackend admin;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 5,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Owner console'),
        bottom: const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: 'Overview'),
            Tab(text: 'Players'),
            Tab(text: 'Send'),
            Tab(text: 'Inbox'),
            Tab(text: 'Settings'),
          ],
        ),
      ),
      body: GameBackground(
        child: SafeArea(
          child: TabBarView(
            children: [
              _OverviewTab(admin: admin),
              _PlayersTab(admin: admin),
              _SendTab(admin: admin),
              _InboxTab(admin: admin),
              _SettingsTab(admin: admin),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Shows a future's value, or its error with a way to try again.
class _Loaded<T> extends StatelessWidget {
  const _Loaded({
    required this.future,
    required this.onRetry,
    required this.builder,
  });
  final Future<T> future;
  final VoidCallback onRetry;
  final Widget Function(BuildContext, T) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = snap.data;
      if (snap.hasError || data == null) {
        return _Message(
          '${snap.error ?? 'Nothing came back.'}',
          action: BigButton(
            label: 'Try again',
            icon: Icons.refresh_rounded,
            secondary: true,
            onPressed: onRetry,
          ),
        );
      }
      return builder(context, data);
    },
  );
}

String _shortDay(String day) {
  final p = day.split('-');
  return p.length == 3 ? '${int.tryParse(p[2]) ?? p[2]}/${p[1]}' : day;
}

String _when(DateTime? t) {
  if (t == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.day}/${t.month} ${two(t.hour)}:${two(t.minute)}';
}

// ---------- overview ----------

class _OverviewTab extends StatefulWidget {
  const _OverviewTab({required this.admin});
  final AdminBackend admin;

  @override
  State<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<_OverviewTab>
    with AutomaticKeepAliveClientMixin {
  late Future<AdminOverview> _future = widget.admin.overview();

  @override
  bool get wantKeepAlive => true;

  void _reload() => setState(() {
    _future = widget.admin.overview();
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.colors;
    return _Loaded<AdminOverview>(
      future: _future,
      onRetry: _reload,
      builder: (context, o) {
        final today = o.days.firstOrNull;
        final peak = o.days.fold(1, (n, d) => d.active > n ? d.active : n);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.all(Space.lg),
            children: [
              _TileGrid(
                tiles: [
                  _Tile('Opened today', today?.active ?? 0),
                  _Tile('Verified today', today?.verified ?? 0),
                  _Tile('Games today', today?.games ?? 0),
                  _Tile('Playing now', o.playing),
                  _Tile('In lobbies', o.lobbies),
                  _Tile('Signed in', o.users),
                  _Tile('Notifications on', o.pushTokens),
                  _Tile('Friend groups', o.groups),
                  _Tile('Premium', o.premium),
                  _Tile('Open reports', o.reportsOpen, alert: true),
                  _Tile('New feedback', o.feedbackNew, alert: true),
                ],
              ),
              const SizedBox(height: Space.lg),
              Text('Last 14 days', style: context.text.titleMedium),
              const SizedBox(height: Space.sm),
              Panel(
                child: o.days.isEmpty
                    ? Text(
                        'No activity recorded yet.',
                        style: TextStyle(color: c.muted),
                      )
                    : Column(
                        children: [
                          for (final d in o.days)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 48,
                                    child: Text(
                                      _shortDay(d.day),
                                      textScaler: TextScaler.noScaling,
                                      style: TextStyle(
                                        color: c.muted,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                          child: LinearProgressIndicator(
                                            value: d.active / peak,
                                            minHeight: 10,
                                            color: c.marigold,
                                            backgroundColor: c.surfaceHigh,
                                          ),
                                        ),
                                        Text(
                                          '${d.active} opened · ${d.verified} verified · '
                                          '${d.rooms} rooms · ${d.games} games · '
                                          '${d.players} players',
                                          style: TextStyle(
                                            color: c.muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: Space.sm),
              Text(
                '"Opened" counts phones that opened the app that day. '
                '"Verified" are the ones that proved they run the real app '
                'from Google Play. Days run midnight to midnight in India.',
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Lays the number tiles out in two to four equal columns.
class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Fewer columns when the text is large, so labels keep their room.
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = (box.maxWidth / (120 * scale)).floor().clamp(2, 4);
      final width = (box.maxWidth - Space.sm * (columns - 1)) / columns;
      return Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [for (final t in tiles) SizedBox(width: width, child: t)],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, {this.alert = false});
  final String label;
  final int value;

  /// Highlighted when there is something to deal with.
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Panel(
      padding: const EdgeInsets.all(Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            style: context.text.headlineSmall?.copyWith(
              color: alert && value > 0 ? c.kumkum : c.marigold,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(label, style: TextStyle(color: c.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

// ---------- players ----------

class _PlayersTab extends StatefulWidget {
  const _PlayersTab({required this.admin});
  final AdminBackend admin;

  @override
  State<_PlayersTab> createState() => _PlayersTabState();
}

class _PlayersTabState extends State<_PlayersTab>
    with AutomaticKeepAliveClientMixin {
  final _query = TextEditingController();
  late Future<List<AdminPlayer>> _recent = widget.admin.recentPlayers();
  bool _searching = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _reload() => setState(() {
    _recent = widget.admin.recentPlayers();
  });

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    try {
      final p = await widget.admin.findPlayer(q);
      if (!mounted) return;
      p == null ? showGameSnack(context, 'No player found for "$q"') : _open(p);
    } catch (e) {
      if (mounted) showGameSnack(context, '$e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _open(AdminPlayer p) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PlayerSheet(admin: widget.admin, player: p),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.colors;
    return ListView(
      padding: const EdgeInsets.all(Space.lg),
      children: [
        TextField(
          controller: _query,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            labelText: 'Player ID or Google email',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: 'Find',
                    icon: const Icon(Icons.arrow_forward_rounded),
                    onPressed: _search,
                  ),
          ),
        ),
        const SizedBox(height: Space.lg),
        Text('Recently active (signed in)', style: context.text.titleMedium),
        const SizedBox(height: Space.sm),
        FutureBuilder<List<AdminPlayer>>(
          future: _recent,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(Space.xl),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final players = snap.data;
            if (snap.hasError || players == null) {
              return Text(
                '${snap.error ?? 'Could not load players.'}',
                style: TextStyle(color: c.muted),
              );
            }
            if (players.isEmpty) {
              return Text(
                'Nobody has signed in with Google yet.',
                style: TextStyle(color: c.muted),
              );
            }
            return Panel(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Column(
                children: [
                  for (final p in players)
                    ListTile(
                      leading: PlayerAvatar(
                        name: p.name ?? '?',
                        size: 40,
                        emoji: p.avatar,
                      ),
                      title: Text(
                        '${p.name ?? 'Player'}'
                        '${p.entitlement.activeAt(DateTime.now()) ? ' 👑' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${p.games} games · ${p.xp} XP · 🔥 ${p.streak}'
                        '${p.lastSeen == null ? '' : ' · ${_when(p.lastSeen)}'}',
                        style: TextStyle(color: c.muted),
                      ),
                      onTap: () => _open(p),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _PlayerSheet extends StatefulWidget {
  const _PlayerSheet({required this.admin, required this.player});
  final AdminBackend admin;
  final AdminPlayer player;

  @override
  State<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<_PlayerSheet> {
  bool _busy = false;

  Future<void> _premium({int? days, bool revoke = false}) async {
    setState(() => _busy = true);
    try {
      await widget.admin.setPremium(
        widget.player.uid,
        days: days,
        revoke: revoke,
      );
      if (!mounted) return;
      Navigator.pop(context);
      scaffoldMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              revoke
                  ? 'Premium removed'
                  : days == null
                  ? 'Premium given, with no end date'
                  : 'Premium given for $days days',
            ),
          ),
        );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showGameSnack(context, '$e');
      }
    }
  }

  Future<void> _notify() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _NotifyDialog(admin: widget.admin, uid: widget.player.uid),
    );
    if (sent == true && mounted) showGameSnack(context, 'Notification sent');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final c = context.colors;
    final ent = p.entitlement;
    final premium = ent.activeAt(DateTime.now());
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                PlayerAvatar(name: p.name ?? '?', size: 52, emoji: p.avatar),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name ?? 'Player', style: context.text.titleLarge),
                      Text(
                        p.guest ? 'Guest (not signed in)' : p.email ?? '',
                        style: TextStyle(color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            InkWell(
              onTap: () => _copy(context, p.uid, 'Player ID'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Text(
                  'ID ${p.uid}  ⧉',
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ),
            ),
            Text(
              '${p.games} games · ${p.xp} XP · 🔥 ${p.streak} '
              '(best ${p.bestStreak}) · notifications '
              '${p.hasPush ? 'on' : 'off'}',
              style: TextStyle(color: c.muted, height: 1.4),
            ),
            const Divider(height: Space.xl),
            Text(
              premium
                  ? ent.until == null
                        ? '👑 Premium, no end date'
                        : '👑 Premium until ${_when(ent.until)}'
                  : 'No Premium',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                for (final (label, days) in const [
                  ('30 days', 30),
                  ('1 year', 365),
                  ('No end date', null),
                ])
                  OutlinedButton(
                    onPressed: _busy ? null : () => _premium(days: days),
                    child: Text('Give $label'),
                  ),
                if (ent.premium)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: c.kumkum),
                    onPressed: _busy ? null : () => _premium(revoke: true),
                    child: const Text('Remove Premium'),
                  ),
              ],
            ),
            const Divider(height: Space.xl),
            OutlinedButton.icon(
              onPressed: p.hasPush ? _notify : null,
              icon: const Icon(Icons.notifications_active_rounded),
              label: Text(
                p.hasPush
                    ? 'Send this player a notification'
                    : 'This player has notifications off',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotifyDialog extends StatefulWidget {
  const _NotifyDialog({required this.admin, required this.uid});
  final AdminBackend admin;
  final String uid;

  @override
  State<_NotifyDialog> createState() => _NotifyDialogState();
}

class _NotifyDialogState extends State<_NotifyDialog> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.admin.sendPush(
        title: _title.text,
        body: _body.text,
        uid: widget.uid,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Notify this player'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _title,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          TextField(
            controller: _body,
            maxLength: 160,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(
              labelText: 'Message',
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _busy ? null : _send, child: const Text('Send')),
    ],
  );
}

// ---------- send ----------

class _SendTab extends StatefulWidget {
  const _SendTab({required this.admin});
  final AdminBackend admin;

  @override
  State<_SendTab> createState() => _SendTabState();
}

class _SendTabState extends State<_SendTab> with AutomaticKeepAliveClientMixin {
  final _title = TextEditingController();
  final _body = TextEditingController();
  late final _campaigns = widget.admin.watchCampaigns();
  bool _busy = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<bool> _confirm(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  /// Counts the phones first, asks, then sends (asking once more at night).
  Future<void> _send() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      showGameSnack(context, 'Write a title and a message first');
      return;
    }
    setState(() => _busy = true);
    try {
      final reach = await widget.admin.sendPush(
        title: title,
        body: body,
        dryRun: true,
      );
      if (!mounted) return;
      final ok = await _confirm(
        'Send to everyone?',
        '"$title"\n$body\n\nThis goes to about $reach phones with '
            'notifications on. It can\'t be taken back.',
        'Send',
      );
      if (!ok) return;
      try {
        await widget.admin.sendPush(title: title, body: body);
      } on AdminException catch (e) {
        // Night in India: the server asks before waking everyone.
        if (e.code != 'failed-precondition' || !mounted) rethrow;
        if (!await _confirm('Send at night?', e.message, 'Send anyway')) return;
        await widget.admin.sendPush(title: title, body: body, force: true);
      }
      if (!mounted) return;
      _title.clear();
      _body.clear();
      showGameSnack(context, 'Sent');
    } catch (e) {
      if (mounted) showGameSnack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.colors;
    return ListView(
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Text(
          'A notification for every phone that has notifications on. Use it '
          'rarely: news people will be glad to get.',
          style: TextStyle(color: c.muted, height: 1.35),
        ),
        const SizedBox(height: Space.md),
        TextField(
          controller: _title,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        TextField(
          controller: _body,
          maxLength: 160,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Message'),
        ),
        const SizedBox(height: Space.sm),
        BigButton(
          label: 'Send to everyone…',
          icon: Icons.campaign_rounded,
          busy: _busy,
          onPressed: _busy ? null : _send,
        ),
        const SizedBox(height: Space.xl),
        Text('Sent before', style: context.text.titleMedium),
        const SizedBox(height: Space.sm),
        StreamBuilder<List<Campaign>>(
          stream: _campaigns,
          builder: (context, snap) {
            final list = snap.data ?? const <Campaign>[];
            if (snap.hasError) {
              return Text('${snap.error}', style: TextStyle(color: c.muted));
            }
            if (list.isEmpty) {
              return Text('Nothing yet.', style: TextStyle(color: c.muted));
            }
            return Panel(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Column(
                children: [
                  for (final k in list)
                    ListTile(
                      title: Text(
                        k.title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${k.body}\n${_when(k.at)} · '
                        '${k.toAll ? 'everyone (${k.reach})' : 'one player'} · '
                        '${k.status}',
                        style: TextStyle(color: c.muted),
                      ),
                      isThreeLine: true,
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

// ---------- inbox ----------

class _InboxTab extends StatefulWidget {
  const _InboxTab({required this.admin});
  final AdminBackend admin;

  @override
  State<_InboxTab> createState() => _InboxTabState();
}

class _InboxTabState extends State<_InboxTab>
    with AutomaticKeepAliveClientMixin {
  late final _inbox = widget.admin.watchInbox();
  bool _showDone = false;

  @override
  bool get wantKeepAlive => true;

  Future<void> _set(InboxItem item, String status) async {
    try {
      await widget.admin.setInboxStatus(item, status);
    } catch (e) {
      if (mounted) showGameSnack(context, 'Could not update: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.colors;
    return StreamBuilder<List<InboxItem>>(
      stream: _inbox,
      builder: (context, snap) {
        if (snap.hasError) return _Message('${snap.error}');
        final all = snap.data;
        if (all == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = _showDone ? all : all.where((i) => i.open).toList();
        return ListView(
          padding: const EdgeInsets.all(Space.lg),
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show handled ones too'),
              value: _showDone,
              onChanged: (v) => setState(() => _showDone = v),
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: Text(
                  'Nothing waiting. 🎉',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted),
                ),
              ),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          InfoChip(
                            label: item.isReport ? 'REPORT' : 'FEEDBACK',
                            color: item.isReport ? c.kumkum : c.teal,
                            filled: item.open,
                          ),
                          InfoChip(label: item.title.toUpperCase()),
                          Text(
                            _when(item.at),
                            style: TextStyle(color: c.muted, fontSize: 12),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.sm),
                      if (item.text.isNotEmpty) SelectableText(item.text),
                      if (item.about != null)
                        Text(
                          'About ${item.about}',
                          style: TextStyle(color: c.muted, fontSize: 12),
                        ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: () => _copy(
                              context,
                              item.from,
                              'Sender\'s player ID',
                            ),
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: const Text('Sender ID'),
                          ),
                          item.open
                              ? TextButton.icon(
                                  onPressed: () => _set(item, 'done'),
                                  icon: const Icon(Icons.check_rounded),
                                  label: const Text('Mark handled'),
                                )
                              : TextButton(
                                  onPressed: () => _set(item, 'new'),
                                  child: const Text('Reopen'),
                                ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ---------- settings ----------

class _SettingsTab extends StatefulWidget {
  const _SettingsTab({required this.admin});
  final AdminBackend admin;

  @override
  State<_SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<_SettingsTab>
    with AutomaticKeepAliveClientMixin {
  final _minBuild = TextEditingController();
  final _latestBuild = TextEditingController();
  final _message = TextEditingController();
  final _updateUrl = TextEditingController();
  final _announcement = TextEditingController();
  bool _premium = false;
  bool _dailyPush = true;
  bool _enforceAppCheck = false;
  bool _wasEnforcing = false;
  bool _busy = false;
  int? _installed;
  late Future<AdminConfig> _future = _load();

  @override
  bool get wantKeepAlive => true;

  Future<AdminConfig> _load() async {
    final config = await widget.admin.loadConfig();
    _minBuild.text = '${config.minBuild}';
    _latestBuild.text = '${config.latestBuild}';
    _message.text = config.message;
    _updateUrl.text = config.updateUrl;
    _announcement.text = config.announcement;
    _premium = config.premium;
    _dailyPush = config.dailyPush;
    _enforceAppCheck = config.enforceAppCheck;
    _wasEnforcing = config.enforceAppCheck;
    _installed = await AppUpdater.currentBuild();
    return config;
  }

  @override
  void dispose() {
    for (final c in [
      _minBuild,
      _latestBuild,
      _message,
      _updateUrl,
      _announcement,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final min = int.tryParse(_minBuild.text.trim()) ?? 0;
    final installed = _installed;
    // Raising the minimum past this phone's own build locks it out too.
    if (installed != null && min > installed) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Block this phone too?'),
          content: Text(
            'Minimum build $min is newer than the build on this phone '
            '($installed). Every phone below $min, this one included, will '
            'be stopped at "Update required".',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save anyway'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    // Requiring the real app locks out every phone that sends no proof.
    if (_enforceAppCheck && !_wasEnforcing) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Only allow the real app?'),
          content: const Text(
            'Phones on versions before 2.10.0, and copies not installed '
            'from Google Play, will be told to update and can\'t play.\n\n'
            'Check Overview first: "Verified today" should be close to '
            '"Opened today". It takes up to a minute to take effect, and '
            'you can switch it off again here at any time.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Require it'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await widget.admin.saveConfig(
        AdminConfig(
          minBuild: min,
          latestBuild: int.tryParse(_latestBuild.text.trim()) ?? 0,
          message: _message.text.trim(),
          updateUrl: _updateUrl.text.trim(),
          announcement: _announcement.text.trim(),
          premium: _premium,
          dailyPush: _dailyPush,
          enforceAppCheck: _enforceAppCheck,
        ),
      );
      _wasEnforcing = _enforceAppCheck;
      if (mounted) showGameSnack(context, 'Saved. Phones pick it up at once.');
    } catch (e) {
      if (mounted) showGameSnack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.colors;
    Widget number(TextEditingController t, String label, String help) =>
        TextField(
          controller: t,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: label,
            helperText: help,
            helperMaxLines: 3,
          ),
        );
    return _Loaded<AdminConfig>(
      future: _future,
      onRetry: () => setState(() {
        _future = _load();
      }),
      // A short form, built whole (not lazily) so every field keeps its
      // state while scrolled away.
      builder: (context, _) => SingleChildScrollView(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Home screen', style: context.text.titleMedium),
            const SizedBox(height: Space.sm),
            TextField(
              controller: _announcement,
              maxLength: 140,
              decoration: const InputDecoration(
                labelText: 'Announcement',
                helperText:
                    'A line at the top of everyone\'s home screen. '
                    'Empty for none.',
                helperMaxLines: 2,
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Evening reminder'),
              subtitle: const Text(
                'A "your daily chit is waiting" notification at 7:30 PM India '
                'time, to players who left reminders on',
              ),
              value: _dailyPush,
              onChanged: (v) => setState(() => _dailyPush = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show the Premium page'),
              subtitle: const Text(
                'Players without Premium see what it offers ("coming soon"). '
                'Players who were given Premium always see it',
              ),
              value: _premium,
              onChanged: (v) => setState(() => _premium = v),
            ),
            const Divider(height: Space.xl),
            Text('Security', style: context.text.titleMedium),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Only allow the real app'),
              subtitle: const Text(
                'Game calls must prove they come from ChitPlay installed from '
                'Google Play (App Check). Older versions are told to update',
              ),
              value: _enforceAppCheck,
              onChanged: (v) => setState(() => _enforceAppCheck = v),
            ),
            const Divider(height: Space.xl),
            Text('Updates', style: context.text.titleMedium),
            Text(
              'This phone has build ${_installed ?? '?'}.',
              style: TextStyle(color: c.muted),
            ),
            const SizedBox(height: Space.sm),
            number(
              _latestBuild,
              'Latest build',
              'Older builds get a "New version available" card they can close.',
            ),
            const SizedBox(height: Space.md),
            number(
              _minBuild,
              'Minimum build',
              'Older builds are stopped at "Update required". 0 blocks nobody.',
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _message,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Update message',
                helperText: 'Shown with both, e.g. "New: daily chits!"',
              ),
            ),
            TextField(
              controller: _updateUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Update link (optional)',
                helperText: 'Opened instead of Google Play. Must be https.',
              ),
            ),
            const SizedBox(height: Space.lg),
            BigButton(
              label: 'Save settings',
              icon: Icons.save_rounded,
              busy: _busy,
              onPressed: _busy ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
