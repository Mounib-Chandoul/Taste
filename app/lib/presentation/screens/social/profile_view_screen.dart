import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import '../../providers/app_providers.dart';
import 'social_widgets.dart';

/// Prevents a double tap from firing the same friend/DM action twice while a
/// rebuild is in flight.
final _pendingActions = <int>{};

/// Read-only view of another account's profile, with friend/DM actions.
class ProfileViewScreen extends ConsumerWidget {
  const ProfileViewScreen({super.key, required this.userId});

  final int userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final async = ref.watch(socialPeopleProvider);
    final api = ref.watch(socialApiProvider);

    return SocialScaffold(
      title: 'profile',
      child: async.when(
        loading: () => const SocialLoading(label: 'loading profile...'),
        error: (error, _) => SocialError(
          '$error',
          onRetry: () => ref.invalidate(socialPeopleProvider),
        ),
        data: (people) {
          if (people == null || api == null) {
            return const SocialError('Connect to a server to view profiles.');
          }
          final person = people.people.where((p) => p.id == userId).firstOrNull;
          if (person == null) {
            return const SocialError('That user is not on this server.');
          }
          final accent = socialColor(person.accent, colors.accent);
          final banner = socialColor(person.banner, colors.cardElevated);
          final isFriend = person.friendState == 'friend';
          final isMe = ref.watch(backendSessionProvider)?.account.id == userId;

          Future<void> act(
              int key, Future<void> Function() call, String done) async {
            if (_pendingActions.contains(key)) return;
            _pendingActions.add(key);
            try {
              await call();
              if (context.mounted) {
                // ref.invalidate throws once this widget leaves the tree.
                ref.invalidate(socialPeopleProvider);
                ref.invalidate(friendsProvider);
                ref.invalidate(blockedUsersProvider);
                ref.invalidate(roomsProvider);
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(done)));
              }
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text('$e')));
              }
            } finally {
              _pendingActions.remove(key);
            }
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              PixelCard(
                padding: EdgeInsets.zero,
                shadowOffset: const Offset(4, 4),
                borderColor: accent,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 110,
                      decoration: BoxDecoration(
                        color: banner,
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(context.style.radius(14)),
                          topRight: Radius.circular(context.style.radius(14)),
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(0, -28),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: colors.card,
                                borderRadius: BorderRadius.circular(
                                    context.style.radius(14)),
                                border: Border.all(color: accent, width: 2.5),
                              ),
                              padding: const EdgeInsets.all(3),
                              child: SocialAvatar(person,
                                  size: 66, showPresence: false),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(person.name,
                                      style: AppTypography.title()),
                                  Text('@${person.username}',
                                      style: AppTypography.caption()),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              PixelCard(
                shadowOffset: const Offset(3, 3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('STATUS',
                        style:
                            AppTypography.label(color: colors.textSecondary)),
                    const SizedBox(height: 8),
                    StatusLine(person, maxLines: 3),
                    if (person.statusUntil > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        'until ${DateTime.fromMillisecondsSinceEpoch(person.statusUntil.toInt() * 1000)}',
                        style: AppTypography.caption(),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text('BIO',
                        style:
                            AppTypography.label(color: colors.textSecondary)),
                    const SizedBox(height: 8),
                    Text(
                      person.bio.isEmpty ? 'no bio yet' : person.bio,
                      style: AppTypography.body(),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        PresenceDot(person.presence, online: person.online),
                        const SizedBox(width: 6),
                        Text(
                          person.online
                              ? '${person.presence} · online now'
                              : '${person.presence} · ${socialAgo(person.lastSeen)} ago',
                          style: AppTypography.caption(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (!isMe && !person.blocked)
                Align(
                  alignment: Alignment.centerLeft,
                  child: PixelButton.label(
                    label: 'BLOCK USER',
                    color: colors.cardElevated,
                    borderColor: colors.red,
                    textColor: colors.red,
                    onTap: () => act(person.id * 3 + 3,
                        () => api.blockUser(person.id), 'User blocked'),
                  ),
                ),
              if (!isMe) const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PixelButton.label(
                      label: switch (person.friendState) {
                        'friend' => 'REMOVE FRIEND',
                        'incoming' => 'ACCEPT REQUEST',
                        'outgoing' => 'CANCEL REQUEST',
                        _ => 'ADD FRIEND',
                      },
                      onTap: () => act(person.id * 3, () async {
                        switch (person.friendState) {
                          case 'incoming':
                            await api.friendAccept(person.id);
                          case 'outgoing':
                          case 'friend':
                            await api.friendRemove(person.id);
                          default:
                            await api.friendRequest(person.id);
                        }
                      }, 'Updated'),
                    ),
                  ),
                  if (person.friendState == 'incoming') ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: PixelButton.label(
                        label: 'DECLINE',
                        color: colors.cardElevated,
                        borderColor: colors.red,
                        textColor: colors.red,
                        onTap: () => act(
                            person.id * 3 + 1,
                            () => api.friendRemove(person.id),
                            'Request declined'),
                      ),
                    ),
                  ],
                  if (isFriend) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: PixelButton.label(
                        label: 'MESSAGE',
                        color: accent,
                        textColor: colors.card,
                        onTap: () => act(person.id * 3 + 2, () async {
                          final room = await api.openDm(person.id);
                          if (context.mounted) {
                            context.push('/chat/${room.id}');
                          }
                        }, 'Opening DM...'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
