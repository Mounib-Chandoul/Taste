import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import '../../../data/models/models.dart';
import '../../app_router.dart';
import '../../providers/app_providers.dart';
import 'social_widgets.dart';

/// The fifth tab: friends, channels, DMs and song recommendations.
/// Uses 10-second polling for room/unread updates — no sockets, no calls.
class SocialScreen extends ConsumerStatefulWidget {
  const SocialScreen({super.key});

  @override
  ConsumerState<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends ConsumerState<SocialScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabs;
  Timer? _poll;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabs = TabController(length: 4, vsync: this);
    _tabs.addListener(() {
      if (!mounted || _error == null) return;
      setState(() => _error = null);
    });
    _startPolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _poll?.cancel();
      _poll = null;
    } else if (state == AppLifecycleState.resumed && mounted) {
      _startPolling();
    }
  }

  void _startPolling() {
    if (_poll != null) return;
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      // This screen stays alive in the PageView while other tabs are shown.
      if (!mounted || ref.read(shellTabProvider) != 3) return;
      final route = appRouter.routerDelegate.currentConfiguration.uri.path;
      // A chat screen has its own polling loop; don't duplicate requests.
      if (route.startsWith('/chat/')) return;
      ref.invalidate(roomsProvider);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() action, String done) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      // ref.invalidate throws after dispose, so it must be guarded too.
      if (mounted) {
        ref.invalidate(socialPeopleProvider);
        ref.invalidate(socialProfileProvider);
        ref.invalidate(friendsProvider);
        ref.invalidate(blockedUsersProvider);
        ref.invalidate(roomsProvider);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _friendAction(SocialProfile person) async {
    await _friendRequest(person, decline: false);
  }

  Future<void> _decline(SocialProfile person) async {
    await _friendRequest(person, decline: true);
  }

  Future<void> _friendRequest(SocialProfile person,
      {required bool decline}) async {
    final api = ref.read(socialApiProvider);
    if (api == null || _busy) return;
    switch (person.friendState) {
      case 'incoming':
        if (decline) {
          await _act(() => api.friendRemove(person.id), 'Request declined');
        } else {
          await _act(() => api.friendAccept(person.id), 'Friend added');
        }
        break;
      case 'friend':
        await _act(() => api.friendRemove(person.id), 'Friend removed');
        break;
      case 'outgoing':
        await _act(() => api.friendRemove(person.id), 'Request cancelled');
        break;
      default:
        await _act(() => api.friendRequest(person.id), 'Request sent');
    }
  }

  Future<void> _joinRoom() async {
    final api = ref.read(socialApiProvider);
    if (api == null || _busy) return;
    final idController = TextEditingController();
    try {
      final id = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: context.colors.card,
          title: Text('join channel', style: AppTypography.title()),
          content: TextField(
            controller: idController,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: AppTypography.body(),
            decoration:
                const InputDecoration(labelText: 'ROOM ID SHARED BY A FRIEND'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('CANCEL')),
            TextButton(
                onPressed: () =>
                    Navigator.pop(ctx, int.tryParse(idController.text.trim())),
                child: const Text('JOIN')),
          ],
        ),
      );
      if (id == null || id <= 0) return;
      await _act(() async {
        final room = await api.joinRoom(id);
        if (mounted) {
          ref.invalidate(roomsProvider);
          context.push('/chat/${room.id}');
        }
      }, 'Joined channel');
    } finally {
      idController.dispose();
    }
  }

  Future<void> _openDm(SocialProfile person) async {
    final api = ref.read(socialApiProvider);
    if (api == null) return;
    await _act(() async {
      final room = await api.openDm(person.id);
      if (mounted) {
        ref.invalidate(roomsProvider);
        context.push('/chat/${room.id}');
      }
    }, 'Opening DM...');
  }

  Future<void> _createRoom() async {
    final api = ref.read(socialApiProvider);
    final colors = context.colors;
    if (api == null || _busy) return;
    final name = TextEditingController();
    final topic = TextEditingController();
    final validation = ValueNotifier<String?>(null);
    try {
      final created = await showDialog<bool>(
        context: context,
        builder: (ctx) => ValueListenableBuilder<String?>(
          valueListenable: validation,
          builder: (context, error, _) => AlertDialog(
            backgroundColor: context.colors.card,
            title: Text('new channel', style: AppTypography.title()),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  maxLength: 64,
                  style: AppTypography.body(),
                  decoration: const InputDecoration(labelText: 'CHANNEL NAME'),
                ),
                TextField(
                  controller: topic,
                  maxLength: 160,
                  style: AppTypography.body(),
                  decoration:
                      const InputDecoration(labelText: 'TOPIC (OPTIONAL)'),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error,
                        style: AppTypography.caption(color: colors.red)),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('CANCEL'),
              ),
              TextButton(
                onPressed: () {
                  if (name.text.trim().isEmpty) {
                    validation.value = 'Give the channel a name first.';
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: const Text('CREATE'),
              ),
            ],
          ),
        ),
      );
      if (created != true) return;
      await _act(
        () async {
          await api.createRoom(name.text.trim(), topic.text.trim());
        },
        'Channel created — share the room ID so friends can join',
      );
    } finally {
      validation.dispose();
      name.dispose();
      topic.dispose();
    }
  }

  Future<void> _manageBlocks() async {
    final api = ref.read(socialApiProvider);
    if (api == null || _busy) return;
    setState(() => _busy = true);
    try {
      final blocked = await api.blockedUsers();
      if (!mounted) return;
      // Release the guard before the sheet opens: UNBLOCK goes through _act.
      setState(() => _busy = false);
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: context.colors.card,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * 0.5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('blocked --list',
                      style: AppTypography.prompt(color: context.colors.cyan)),
                  const SizedBox(height: 12),
                  Expanded(
                    child: blocked.isEmpty
                        ? Center(
                            child: Text('No blocked users.',
                                style: AppTypography.caption()))
                        : ListView.separated(
                            itemCount: blocked.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, index) {
                              final person = blocked[index];
                              return Row(
                                children: [
                                  SocialAvatar(person, size: 38),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(person.name,
                                        style: AppTypography.label()),
                                  ),
                                  PixelButton.label(
                                    label: 'UNBLOCK',
                                    onTap: () async {
                                      await _act(
                                          () => api.unblockUser(person.id),
                                          '${person.name} unblocked');
                                      if (ctx.mounted) Navigator.pop(ctx);
                                    },
                                  ),
                                ],
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final session = ref.watch(backendSessionProvider);
    final peopleAsync = ref.watch(socialPeopleProvider);
    final roomsAsync = ref.watch(roomsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text('user@aesthetic ~ \$ social',
              style: AppTypography.prompt(color: colors.cyan)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              Text('Social', style: AppTypography.display()),
              const Spacer(),
              PixelButton.icon(
                icon: Icons.qr_code_rounded,
                size: 42,
                iconSize: 22,
                color: colors.accent,
                iconColor: colors.card,
                tooltip: 'Add friend by QR code',
                onTap: () => context.push('/add-friend'),
              ),
              const SizedBox(width: 8),
              PixelButton.icon(
                icon: Icons.group_add_outlined,
                size: 42,
                iconSize: 22,
                tooltip: 'Join a channel by ID',
                onTap: _joinRoom,
              ),
              const SizedBox(width: 8),
              PixelButton.icon(
                icon: Icons.block_outlined,
                size: 42,
                iconSize: 22,
                tooltip: 'Manage blocked users',
                onTap: _manageBlocks,
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child:
                Text(_error!, style: AppTypography.caption(color: colors.red)),
          ),
        Expanded(
          child: session == null
              ? const _OfflineSocial()
              : peopleAsync.when(
                  loading: () => const SocialLoading(label: 'connecting...'),
                  error: (error, _) => SocialError(
                    '$error',
                    onRetry: () => ref.invalidate(socialPeopleProvider),
                  ),
                  data: (people) {
                    if (people == null) return const _OfflineSocial();
                    return Column(
                      children: [
                        _MeCard(person: people.me),
                        TabBar(
                          controller: _tabs,
                          labelStyle: AppTypography.label(),
                          unselectedLabelStyle:
                              AppTypography.label(color: colors.textSecondary),
                          labelColor: colors.accent,
                          unselectedLabelColor: colors.textSecondary,
                          indicatorColor: colors.accent,
                          indicatorWeight: 3,
                          tabs: [
                            const Tab(text: 'CHATS'),
                            Tab(
                              child: Badge.count(
                                count: people.people
                                    .where((p) => p.friendState == 'incoming')
                                    .length,
                                isLabelVisible: people.people
                                    .any((p) => p.friendState == 'incoming'),
                                child: const Text('REQUESTS'),
                              ),
                            ),
                            const Tab(text: 'FRIENDS'),
                            const Tab(text: 'DISCOVER'),
                          ],
                        ),
                        Expanded(
                          child: TabBarView(
                            controller: _tabs,
                            children: [
                              _RoomsTab(
                                async: roomsAsync,
                                onCreate: _createRoom,
                                onRetry: () => ref.invalidate(roomsProvider),
                              ),
                              _PeopleTab(
                                people: people.people
                                    .where((p) => p.friendState == 'incoming')
                                    .toList(),
                                busy: _busy,
                                onAction: _friendAction,
                                onDecline: _decline,
                                onDm: _openDm,
                                empty: 'No pending requests. Scan a QR code or '
                                    'find someone in DISCOVER.',
                                allowAdd: false,
                              ),
                              _PeopleTab(
                                people: people.people
                                    .where((p) => p.friendState == 'friend')
                                    .toList(),
                                busy: _busy,
                                onAction: _friendAction,
                                onDecline: _decline,
                                onDm: _openDm,
                                empty:
                                    'No friends yet — find people in DISCOVER.',
                                allowAdd: false,
                              ),
                              _PeopleTab(
                                people: people.people,
                                busy: _busy,
                                onAction: _friendAction,
                                onDecline: _decline,
                                onDm: _openDm,
                                empty:
                                    'You are the only one here. Share the APK '
                                    'and server URL with a friend.',
                                allowAdd: true,
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _MeCard extends StatelessWidget {
  const _MeCard({required this.person});

  final SocialProfile person;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = socialColor(person.accent, colors.accent);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: PixelCard(
        padding: const EdgeInsets.all(12),
        shadowOffset: const Offset(4, 4),
        borderColor: accent,
        child: Row(
          children: [
            SocialAvatar(person, size: 50),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(person.name, style: AppTypography.title()),
                  const SizedBox(height: 3),
                  StatusLine(person),
                  const SizedBox(height: 3),
                  Text('@${person.username} · ${person.presence}',
                      style: AppTypography.caption()),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PixelButton.label(
                  label: 'QR ADD',
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  color: accent,
                  textColor: colors.card,
                  onTap: () => context.push('/add-friend'),
                ),
                const SizedBox(height: 5),
                PixelButton.label(
                  label: 'EDIT',
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  onTap: () => context.push('/profile/edit'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RoomsTab extends StatelessWidget {
  const _RoomsTab({
    required this.async,
    required this.onCreate,
    required this.onRetry,
  });

  final AsyncValue<List<ChatRoom>> async;
  final VoidCallback onCreate;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      children: [
        async.when(
          loading: () => const SocialLoading(label: 'loading channels...'),
          error: (error, _) => SocialError(
            '$error',
            onRetry: onRetry,
          ),
          data: (rooms) {
            if (rooms.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.forum_outlined, color: colors.accent, size: 34),
                    const SizedBox(height: 8),
                    Text('no channels or DMs yet',
                        style: AppTypography.prompt(color: colors.accent)),
                    const SizedBox(height: 6),
                    Text('Add a friend in DISCOVER, then DM them.',
                        style: AppTypography.caption()),
                  ],
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 80),
              itemCount: rooms.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final room = rooms[index];
                final accent = socialColor(room.accent, colors.accent);
                return PixelCard(
                  onTap: () => context.push('/chat/${room.id}'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  shadowOffset: const Offset(3, 3),
                  borderColor: room.unread > 0 ? accent : colors.border,
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.18),
                          borderRadius:
                              BorderRadius.circular(context.style.radius(9)),
                          border: Border.all(color: accent, width: 2),
                        ),
                        child: Icon(
                          room.isDm ? Icons.person_outline : Icons.tag,
                          color: accent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    room.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.label(),
                                  ),
                                ),
                                if (room.unread > 0) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: accent,
                                      borderRadius: BorderRadius.circular(
                                          context.style.radius(7)),
                                    ),
                                    child: Text('${room.unread}',
                                        style: AppTypography.label(
                                            color: colors.card)),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              room.lastMessage.isEmpty
                                  ? room.topic.isEmpty
                                      ? 'no messages yet'
                                      : room.topic
                                  : room.lastMessage,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(socialAgo(room.lastAt ?? 0),
                          style: AppTypography.caption()),
                    ],
                  ),
                );
              },
            );
          },
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: PixelButton.icon(
            icon: Icons.add_comment_outlined,
            size: 50,
            iconSize: 24,
            color: colors.accent,
            iconColor: colors.card,
            onTap: onCreate,
            tooltip: 'New channel',
          ),
        ),
      ],
    );
  }
}

class _PeopleTab extends StatelessWidget {
  const _PeopleTab({
    required this.people,
    required this.busy,
    required this.onAction,
    required this.onDecline,
    required this.onDm,
    required this.empty,
    required this.allowAdd,
  });

  final List<SocialProfile> people;
  final bool busy;
  final Future<void> Function(SocialProfile) onAction;
  final Future<void> Function(SocialProfile) onDecline;
  final Future<void> Function(SocialProfile) onDm;
  final String empty;
  final bool allowAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (people.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(empty,
              textAlign: TextAlign.center, style: AppTypography.caption()),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 90),
      itemCount: people.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final person = people[index];
        final accent = socialColor(person.accent, colors.accent);
        final state = person.friendState;
        final actionLabel = switch (state) {
          'friend' => 'REMOVE',
          'incoming' => 'ACCEPT',
          'outgoing' => 'CANCEL',
          _ => 'ADD',
        };
        return PixelCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shadowOffset: const Offset(3, 3),
          borderColor: accent.withValues(alpha: 0.7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () => context.push('/profile/${person.id}'),
                    child: SocialAvatar(person, size: 44),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => context.push('/profile/${person.id}'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(person.name, style: AppTypography.label()),
                          const SizedBox(height: 2),
                          Text('@${person.username}',
                              style: AppTypography.caption()),
                        ],
                      ),
                    ),
                  ),
                  PresenceDot(person.presence, online: person.online, size: 10),
                ],
              ),
              if (person.statusLive) ...[
                const SizedBox(height: 8),
                StatusLine(person),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  if (state == 'friend')
                    Expanded(
                      child: PixelButton.label(
                        label: 'MESSAGE',
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 7),
                        color: accent,
                        textColor: colors.card,
                        onTap: busy ? null : () => onDm(person),
                      ),
                    ),
                  if (state == 'friend') const SizedBox(width: 8),
                  if (state == 'incoming') ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: PixelButton.label(
                        label: 'DECLINE',
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 7),
                        color: colors.cardElevated,
                        borderColor: colors.red,
                        textColor: colors.red,
                        onTap: busy ? null : () => onDecline(person),
                      ),
                    ),
                  ],
                  if (allowAdd || state != 'none')
                    Expanded(
                      child: PixelButton.label(
                        label: actionLabel,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 7),
                        onTap: busy ? null : () => onAction(person),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OfflineSocial extends StatelessWidget {
  const _OfflineSocial();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.people_outline, size: 42, color: colors.accent),
            const SizedBox(height: 14),
            Text('connect to your server',
                style: AppTypography.prompt(color: colors.accent)),
            const SizedBox(height: 10),
            Text(
              'Sign in on the Login screen to chat with friends, share songs '
              'and customize a profile. Everything stays on your own server.',
              textAlign: TextAlign.center,
              style: AppTypography.body(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
