import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/core.dart';
import '../data/models/models.dart';
import 'providers/app_providers.dart';
import 'providers/chat_invites.dart';
import 'screens/artist/artist_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/detail/collection_detail_screen.dart';
import 'screens/now_playing/now_playing_screen.dart';
import 'screens/settings/users_screen.dart';
import 'screens/social/chat_room_screen.dart';
import 'screens/social/join_chat_screen.dart';
import 'screens/social/profile_editor_screen.dart';
import 'screens/social/profile_view_screen.dart';
import 'screens/social/qr_friend_screen.dart';
import 'screens/splash/splash_screen.dart';
import 'shell/app_shell.dart';

/// Single router instance so session helpers can navigate on 401/logout.
final appRouter = createAppRouter();

/// Guards the one-time pre-hash query check below. Flutter web's hash router
/// cannot see `?s=...&r=...` before the '#', so we read Uri.base exactly once
/// at startup and never let it redirect later /login or /chat routes again.
bool _baseInviteHandled = false;

GoRouter createAppRouter() {
  return GoRouter(
    initialLocation: '/splash',
    redirect: (context, state) {
      // Android custom-scheme links arrive as musiclab://chat?... . The web
      // fallback puts the same query after Flutter's route hash:
      // /player/#/?s=...&r=... . Older links with the query before the hash
      // are still accepted once at startup via Uri.base. Remember the invite
      // and start at Splash: it restores the session (or sends the user to
      // login) before the join happens. No auth guard lives here by design.
      if (!_baseInviteHandled) {
        _baseInviteHandled = true;
        final baseQ = Uri.base.queryParameters;
        final baseRoom = int.tryParse(baseQ['r'] ?? '') ?? 0;
        if (baseRoom > 0 && baseQ.containsKey('s')) {
          rememberChatInvite(baseQ['s'] ?? '', baseRoom);
          return '/splash';
        }
      }
      final q = state.uri.queryParameters;
      final room = int.tryParse(q['r'] ?? '') ?? 0;
      final isAppLink = state.uri.scheme == 'musiclab' &&
          state.uri.host == 'chat' &&
          room > 0;
      final isWebLink =
          state.uri.path != '/join-chat' && room > 0 && q.containsKey('s');
      if ((isAppLink || isWebLink) && state.uri.path != '/splash') {
        rememberChatInvite(q['s'] ?? '', room);
        return '/splash';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/',
        builder: (context, state) => const AppShell(),
      ),
      GoRoute(
        path: '/users',
        builder: (context, state) => const UsersScreen(),
      ),
      GoRoute(
        path: '/profile/edit',
        builder: (context, state) => const ProfileEditorScreen(),
      ),
      GoRoute(
        path: '/add-friend',
        builder: (context, state) => const QrFriendScreen(),
      ),
      GoRoute(
        path: '/profile/:id',
        builder: (context, state) => ProfileViewScreen(
            userId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
      ),
      GoRoute(
        path: '/chat/:roomId',
        builder: (context, state) => ChatRoomScreen(
          roomId: int.tryParse(state.pathParameters['roomId'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/join-chat',
        builder: (context, state) => JoinChatScreen(
          server: state.uri.queryParameters['s'] ?? '',
          roomId: int.tryParse(state.uri.queryParameters['r'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/now-playing',
        pageBuilder: (context, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          child: const NowPlayingScreen(),
          transitionDuration: const Duration(milliseconds: 260),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          transitionsBuilder: (context, animation, secondary, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutBack,
              reverseCurve: Curves.easeIn,
            );
            return SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(curved),
              child: FadeTransition(opacity: curved, child: child),
            );
          },
        ),
      ),
      GoRoute(
        path: '/playlist/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return Consumer(
            builder: (context, ref, _) {
              final playlists = ref.watch(playlistsProvider).asData?.value ??
                  const <Playlist>[];
              final playlist = playlists.firstWhere(
                (p) => p.id == id,
                orElse: () => Playlist(
                  id: id,
                  title: 'Playlist',
                  description: '',
                  coverUrl: '',
                  trackIds: const [],
                ),
              );
              return CollectionDetailScreen(
                args: CollectionDetailArgs.playlist(playlist),
              );
            },
          );
        },
      ),
      GoRoute(
        path: '/album',
        builder: (context, state) {
          final extra = state.extra as Map<String, String>? ?? const {};
          return CollectionDetailScreen(
            args: CollectionDetailArgs.album(
              title: extra['title'] ?? 'Album',
              artist: extra['artist'] ?? 'Unknown',
              artUrl: extra['artUrl'] ?? '',
            ),
          );
        },
      ),
      // Deep-link form: /album/<title>?artist=...&art=...
      GoRoute(
        path: '/album/:title',
        builder: (context, state) => CollectionDetailScreen(
          args: CollectionDetailArgs.album(
            title:
                Uri.decodeComponent(state.pathParameters['title'] ?? 'Album'),
            artist: state.uri.queryParameters['artist'] ?? 'Unknown',
            artUrl: state.uri.queryParameters['art'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/artist/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return ArtistScreen(artistId: id);
        },
      ),
    ],
    // Never show Flutter's raw red error screen on a bad deep link.
    errorBuilder: (context, state) => _RouteError(
      message: state.error?.toString() ?? 'Unknown route: ${state.uri}',
    ),
  );
}

class _RouteError extends StatelessWidget {
  const _RouteError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: PixelCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, size: 48, color: colors.purple),
                const SizedBox(height: 12),
                Text('lost signal', style: AppTypography.display()),
                const SizedBox(height: 8),
                Text(
                  'That screen does not exist. Head back to your library.',
                  textAlign: TextAlign.center,
                  style: AppTypography.caption(),
                ),
                const SizedBox(height: 6),
                Text(message,
                    textAlign: TextAlign.center,
                    style: AppTypography.caption(color: colors.textSecondary)),
                const SizedBox(height: 18),
                PixelButton.label(
                  label: 'GO HOME',
                  color: colors.accent,
                  textColor: colors.card,
                  onTap: () => context.go('/'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
