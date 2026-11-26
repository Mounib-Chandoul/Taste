import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import '../../../data/models/models.dart';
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
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  Timer? _poll;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) ref.invalidate(roomsProvider);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() action, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(socialPeopleProvider);
      ref.invalidate(socialProfileProvider);
      ref.invalidate(friendsProvider);
      ref.invalidate(roomsProvider);
      if (mounted) {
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
    final api = ref.read(socialApiProvider);
    if (api == null) return;
    switch (person.friendState) {
      case 'incoming':
        await _act(() => api.friendAccept(person.id), 'Friend added');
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

  Future<void> _openDm(SocialProfile person) async {
    final api = ref.read(socialApiProvider);
    if (api == null) return;
    await _act(() async {
      final room = await api.openDm(person.id);
      ref.invalidate(roomsProvider);
      if (mounted) context.push('/chat/${room.id}');
    }, 'Opening DM...');
  }

  Future<void> _createRoom() async {
    final api = ref.read(socialApiProvider);
    if (api == null) return;
    final name = TextEditingController();
    final topic = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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
              decoration: const InputDecoration(labelText: 'TOPIC (OPTIONAL)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('CREATE'),
          ),
        ],
      ),
    );
    if (created != true || name.text.trim().isEmpty) return;
    await _act(
      () async {
        await api.createRoom(name.text.trim(), topic.text.trim());
      },
      'Channel created — share the server URL so friends can join',
    );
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
          child: Text('Social', style: AppTypography.display()),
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
                          tabs: const [
                            Tab(text: 'CHATS'),
                            Tab(text: 'FRIENDS'),
                            Tab(text: 'DISCOVER'),
                          ],
                        ),
                        Expanded(
                          child: TabBarView(
                            controller: _tabs,
                            children: [
                              _RoomsTab(
                                async: roomsAsync,
                                onCreate: _createRoom,
                              ),
                              _PeopleTab(
                                people: people.people
                                    .where((p) => p.friendState == 'friend')
                                    .toList(),
                                busy: _busy,
                                onAction: _friendAction,
                                onDm: _openDm,
                                empty:
                                    'No friends yet — find people in DISCOVER.',
                                allowAdd: false,
                              ),
                              _PeopleTab(
                                people: people.people,
                                busy: _busy,
                                onAction: _friendAction,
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
            PixelButton.label(
              label: 'EDIT',
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              onTap: () => context.push('/profile/edit'),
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
  });

  final AsyncValue<List<ChatRoom>> async;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      children: [
        async.when(
          loading: () => const SocialLoading(label: 'loading channels...'),
          error: (error, _) => SocialError(
            '$error',
            onRetry: () {},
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
    required this.onDm,
    required this.empty,
    required this.allowAdd,
  });

  final List<SocialProfile> people;
  final bool busy;
  final Future<void> Function(SocialProfile) onAction;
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
