import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/services/app_updater.dart';
import '../../core/services/feedback.dart';
import '../../core/services/invite_links.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/festivals.dart';
import '../../data/app_config.dart';
import '../../data/game_repository.dart';
import '../../data/models.dart';
import '../widgets/common.dart';
import '../widgets/movie_list_picker.dart';
import '../widgets/paper_card.dart';
import '../widgets/today_panel.dart';
import 'groups_screen.dart';
import 'history_screen.dart';
import 'onboarding_screen.dart';
import 'profile_screen.dart';
import 'room_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RouteAware {
  final _name = TextEditingController();
  bool _busy = false;
  bool _loadedName = false;
  InviteLinks? _invites;

  /// A code from an invite link, waiting for the player's name.
  String? _inviteCode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedName) return;
    _loadedName = true;
    final s = Services.of(context);
    _name.text = s.prefs.playerName;
    s.feedback
      ..setMusic(Music.menu)
      ..warmUp();
    _invites = s.invites..addListener(_onInvite);
    final route = ModalRoute.of(context);
    if (route != null) routeObserver.subscribe(this, route);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onInvite());
    _config = s.repo.watchAppConfig();
    _checkIn();
  }

  late Stream<AppConfig> _config;

  /// Once a day: tells the server the app was opened (an anonymous count).
  void _checkIn() {
    final s = Services.read(context);
    if (!s.prefs.daily.takeCheckIn()) return;
    AppUpdater.currentBuild()
        .then((build) => s.repo.checkIn(build ?? 0))
        .catchError((_) {});
  }

  @override
  void dispose() {
    _invites?.removeListener(_onInvite);
    routeObserver.unsubscribe(this);
    _name.dispose();
    super.dispose();
  }

  /// Back on the home screen after a game: join an invite that came in.
  /// A new day may have started meanwhile, so the daily card is redrawn.
  @override
  void didPopNext() {
    _onInvite();
    _checkIn();
    if (mounted) setState(() {});
  }

  /// An invite link was opened. Joins straight away when we know the
  /// player's name and nothing else is on screen.
  void _onInvite() {
    final invites = _invites;
    if (!mounted || invites == null) return;
    if (invites.pendingGroup != null &&
        ModalRoute.of(context)?.isCurrent == true) {
      final code = invites.takeGroup()!;
      Navigator.push(context, gameRoute(GroupsScreen(joinCode: code)));
      return;
    }
    if (invites.pending == null) return;
    if (ModalRoute.of(context)?.isCurrent != true) {
      scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            'Invite to room ${invites.pending} — it opens when you '
            'come back to the home screen.',
          ),
        ),
      );
      return;
    }
    final code = invites.take()!;
    if (_name.text.trim().isEmpty) {
      setState(() => _inviteCode = code);
      showGameSnack(context, 'Enter your name, then tap Join to enter $code');
      return;
    }
    _join(code: code);
  }

  String? _validName() {
    final n = _name.text.trim();
    if (n.isEmpty || n.length > 16) {
      Services.read(context).feedback
        ..play(Sfx.error)
        ..error();
    }
    if (n.isEmpty) {
      showGameSnack(context, 'Enter your name first');
      return null;
    }
    if (n.length > 16) {
      showGameSnack(context, 'Names can be at most 16 characters');
      return null;
    }
    Services.of(context).prefs.playerName = n;
    return n;
  }

  Future<void> _quickMatch(GameMode mode) async {
    final name = _validName();
    if (name == null) return;
    final s = Services.of(context);
    setState(() => _busy = true);
    try {
      _open(await s.repo.quickMatch(mode, name, s.prefs.avatar));
    } on GameException catch (e) {
      if (mounted) showGameSnack(context, e.message);
    } catch (_) {
      if (mounted) showGameSnack(context, 'Could not reach the game server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create(GameMode mode, {int bots = 0}) async {
    final name = _validName();
    if (name == null) return;
    final s = Services.of(context);
    // Movie games ask once which list the group knows (English by default).
    if (mode != GameMode.kingQueen && !s.prefs.movieListChosen) {
      final picked = await askMovieList(context, s.prefs);
      if (picked == null || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final r = await s.repo.createRoom(
        name,
        mode: mode,
        avatar: s.prefs.avatar,
        category: Category.values.byName(s.prefs.movieList),
      );
      // Practice: fill the table with bots; Start is one tap away.
      for (var i = 0; i < bots; i++) {
        await s.repo.addBot(r.roomId);
      }
      _open(r.roomId);
    } on GameException catch (e) {
      if (mounted) showGameSnack(context, e.message);
    } catch (_) {
      if (mounted) showGameSnack(context, 'Could not reach the game server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join({String? code}) async {
    final name = _validName();
    if (name == null) return;
    code ??= _inviteCode;
    _inviteCode = null;
    final roomId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => JoinSheet(name: name, initialCode: code),
    );
    if (roomId != null) _open(roomId);
  }

  void _open(String roomId) {
    if (!mounted) return;
    Services.of(context).prefs.activeRoomId = roomId;
    Navigator.of(
      context,
    ).push(gameRoute(RoomScreen(roomId: roomId), name: RoomScreen.routeName));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: GameBackground(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.all(Space.xl),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight - 48),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _ProfileChip(
                              onTap: () => Navigator.push(
                                context,
                                gameRoute(const ProfileScreen()),
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Friend groups',
                          icon: const Icon(Icons.groups_rounded),
                          onPressed: () => Navigator.push(
                            context,
                            gameRoute(const GroupsScreen()),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Match history',
                          icon: const Icon(Icons.history_rounded),
                          onPressed: () => Navigator.push(
                            context,
                            gameRoute(const HistoryScreen()),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Settings',
                          icon: const Icon(Icons.tune_rounded),
                          onPressed: () => Navigator.push(
                            context,
                            gameRoute(const SettingsScreen()),
                          ),
                        ),
                      ],
                    ),
                    if (Theme.of(context).extension<FestivalTheme>()?.festival
                        case final f?)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.sm),
                        child: Text(
                          f.greeting,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: c.marigold,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    StreamBuilder<AppConfig>(
                      stream: _config,
                      builder: (context, snap) =>
                          _Announcement(text: snap.data?.announcement),
                    ),
                    const SizedBox(height: Space.md),
                    const TodayCard(),
                    const SizedBox(height: Space.lg),
                    const _Hero(),
                    const SizedBox(height: Space.xl),
                    const GoldText('ChitPlay', textAlign: TextAlign.center),
                    Text(
                      'The paper-chit party games',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: Space.xxl),
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      maxLength: 16,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Your name',
                        prefixIcon: Icon(Icons.person_rounded),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                    BigButton(
                      label: _inviteCode == null
                          ? 'Join with a code'
                          : 'Join room $_inviteCode',
                      icon: Icons.login_rounded,
                      secondary: true,
                      onPressed: _busy ? null : _join,
                    ),
                    const SizedBox(height: Space.md),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '🌐 Play online',
                            style: context.text.titleMedium,
                          ),
                          Text(
                            'Get matched with players right now. Bots fill '
                            'any empty seats.',
                            style: TextStyle(color: c.muted, height: 1.3),
                          ),
                          const SizedBox(height: Space.sm),
                          Row(
                            children: [
                              Expanded(
                                child: BigButton(
                                  label: '🎬 Movies',
                                  busy: _busy,
                                  onPressed: () => _quickMatch(GameMode.movie),
                                ),
                              ),
                              const SizedBox(width: Space.sm),
                              Expanded(
                                child: BigButton(
                                  label: '👑 K & Q',
                                  busy: _busy,
                                  onPressed: () =>
                                      _quickMatch(GameMode.kingQueen),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                    Text(
                      'Or start a new game',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: Space.sm),
                    _ModeCard(
                      emoji: '🎬',
                      title: 'Movie Chits',
                      tagline:
                          'Pass folded movie chits around a circle. '
                          'First to collect four of a kind wins!',
                      players: '3–10 players',
                      button: 'New Movie Chits room',
                      busy: _busy,
                      onCreate: () => _create(GameMode.movie),
                      onPractice: () => _create(GameMode.movie, bots: 3),
                      mode: GameMode.movie,
                    ),
                    const SizedBox(height: Space.md),
                    _ModeCard(
                      emoji: '👑',
                      title: 'King & Queen',
                      tagline:
                          'Pick a secret role. The King hunts the Queen, the '
                          'Queen hunts the Police… wrong guesses swap roles!',
                      players: '4–10 players',
                      button: 'New King & Queen room',
                      busy: _busy,
                      onCreate: () => _create(GameMode.kingQueen),
                      onPractice: () => _create(GameMode.kingQueen, bots: 3),
                      mode: GameMode.kingQueen,
                    ),
                    const SizedBox(height: Space.md),
                    _ModeCard(
                      emoji: '🎭',
                      title: 'Dumb Charades',
                      tagline:
                          'Act out a movie without a word. Everyone else '
                          'picks the title on their phone — fastest wins!',
                      players: '3–10 players, in the same room',
                      button: 'New Charades room',
                      busy: _busy,
                      onCreate: () => _create(GameMode.charades),
                      mode: GameMode.charades,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The developer's one-line announcement; closing it hides that text.
class _Announcement extends StatelessWidget {
  const _Announcement({required this.text});
  final String? text;

  @override
  Widget build(BuildContext context) {
    final prefs = Services.of(context).prefs;
    final t = text;
    final c = context.colors;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        if (t == null || prefs.dismissedAnnouncement == t) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: Space.md),
          child: Panel(
            padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, 0, Space.xs),
            child: Row(
              children: [
                const ExcludeSemantics(
                  child: Text('📣', style: TextStyle(fontSize: 20)),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    t,
                    style: TextStyle(
                      color: c.onSurface,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => prefs.dismissedAnnouncement = t,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One game mode on the home screen, with its own create button.
class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.emoji,
    required this.title,
    required this.tagline,
    required this.players,
    required this.button,
    required this.busy,
    required this.onCreate,
    this.onPractice,
    required this.mode,
  });

  final GameMode mode;
  final String emoji;
  final String title;
  final String tagline;
  final String players;
  final String button;
  final bool busy;
  final VoidCallback onCreate;

  /// Null for modes bots can't play (they can't act out charades).
  final VoidCallback? onPractice;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Panel(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Text(emoji, style: const TextStyle(fontSize: 34)),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.titleLarge),
                    Text(
                      players,
                      style: TextStyle(
                        color: c.teal,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text(tagline, style: TextStyle(color: c.muted, height: 1.35)),
          const SizedBox(height: Space.md),
          BigButton(
            label: button,
            icon: Icons.add_circle_rounded,
            busy: busy,
            onPressed: onCreate,
          ),
          if (onPractice != null) ...[
            const SizedBox(height: Space.sm),
            BigButton(
              label: 'Practice with bots',
              icon: Icons.smart_toy_rounded,
              secondary: true,
              busy: busy,
              onPressed: onPractice,
            ),
          ],
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              gameRoute(OnboardingScreen(mode: mode)),
            ),
            icon: Icon(Icons.menu_book_rounded, color: c.teal, size: 18),
            label: Text(
              'How to play $title',
              style: TextStyle(color: c.teal, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    const names = ['Avatar', 'Avatar', 'Avatar', 'Avatar'];
    return SizedBox(
      height: 150,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (var i = 0; i < 4; i++)
            Transform.translate(
              offset: Offset((i - 1.5) * 52, (i - 1.5).abs() * 6),
              child: Transform.rotate(
                angle: (i - 1.5) * 0.14,
                child: PaperSlip(
                  label: names[i],
                  width: 78,
                  state: SlipState.winning,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class JoinSheet extends StatefulWidget {
  const JoinSheet({super.key, required this.name, this.initialCode});
  final String name;

  /// From an invite link: filled in and joined right away.
  final String? initialCode;

  @override
  State<JoinSheet> createState() => _JoinSheetState();
}

class _JoinSheetState extends State<JoinSheet> {
  late final _code = TextEditingController(text: widget.initialCode ?? '');

  @override
  void initState() {
    super.initState();
    if (widget.initialCode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _submit());
    }
  }

  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final code = _code.text.trim().toUpperCase();
    if (code.length != 6) {
      setState(() => _error = 'Room codes have 6 letters and numbers');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = Services.of(context);
      final r = await s.repo.joinRoom(
        code,
        widget.name,
        avatar: s.prefs.avatar,
      );
      if (mounted) Navigator.pop(context, r.roomId);
    } on GameException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Could not reach the game server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.xl,
        0,
        Space.xl,
        MediaQuery.of(context).viewInsets.bottom + Space.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Join a room', style: context.text.titleLarge),
          const SizedBox(height: Space.sm),
          Text(
            'Ask the host for the 6-character room code.',
            style: TextStyle(color: c.muted),
          ),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _code,
            autofocus: widget.initialCode == null,
            maxLength: 6,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
              TextInputFormatter.withFunction(
                (_, v) => v.copyWith(text: v.text.toUpperCase()),
              ),
            ],
            onSubmitted: (_) => _submit(),
            style: context.text.headlineMedium?.copyWith(letterSpacing: 10),
            decoration: InputDecoration(
              hintText: 'ABC234',
              counterText: '',
              errorText: _error,
            ),
          ),
          const SizedBox(height: Space.lg),
          BigButton(
            label: 'Join',
            icon: Icons.login_rounded,
            busy: _busy,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

/// Your avatar and level; opens the profile.
class _ProfileChip extends StatelessWidget {
  const _ProfileChip({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Services.of(context);
    final prefs = s.prefs;
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([prefs, s.premium]),
      builder: (context, _) => Semantics(
        button: true,
        label: 'Your profile, level ${prefs.stats.level}',
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
            decoration: BoxDecoration(
              color: c.surfaceHigh.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: c.outline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PlayerAvatar(
                  name: prefs.playerName.isEmpty ? '?' : prefs.playerName,
                  size: 34,
                  emoji: prefs.avatar,
                ),
                const SizedBox(width: Space.sm),
                Flexible(
                  child: Text(
                    '${s.isPremium ? '👑 ' : ''}Lv ${prefs.stats.level}',
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(
                      color: c.marigold,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
