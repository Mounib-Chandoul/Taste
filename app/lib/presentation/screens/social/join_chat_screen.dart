import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import '../../providers/app_providers.dart';
import '../../providers/chat_invites.dart';
import 'social_widgets.dart';

/// Handles `musiclab://chat?s=<server>&r=<room id>` invites.
///
/// If the invite is for the server the user is already signed into it joins
/// immediately. Otherwise it asks them to sign into that server first — no
/// token or secret is ever carried in the invite.
class JoinChatScreen extends ConsumerStatefulWidget {
  const JoinChatScreen({
    super.key,
    required this.server,
    required this.roomId,
  });

  final String server;
  final int roomId;

  @override
  ConsumerState<JoinChatScreen> createState() => _JoinChatScreenState();
}

class _JoinChatScreenState extends ConsumerState<JoinChatScreen> {
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryJoin());
  }

  Future<void> _tryJoin() async {
    if (!mounted || _busy) return;
    final session = ref.read(backendSessionProvider);
    final api = session?.api;
    if (api == null) {
      // Preserve the invite across the login screen; LoginScreen resumes it.
      rememberChatInvite(widget.server, widget.roomId);
      _signIn();
      return;
    }
    if (widget.server.isNotEmpty && !sameServer(widget.server, api.base)) {
      setState(() =>
          _error = 'This invite is for ${widget.server}. Sign in there first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final room = await api.joinRoom(widget.roomId);
      if (!mounted) return;
      unawaited(clearPendingChatInvite());
      ref.invalidate(roomsProvider);
      context.go('/chat/${room.id}');
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _signIn() {
    ref.read(serverPrefillProvider.notifier).state =
        widget.server.isEmpty ? null : widget.server;
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SocialScaffold(
      title: 'channel invite',
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: PixelCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('user@aesthetic ~ \$ join --room=${widget.roomId}',
                    style: AppTypography.prompt(color: colors.accent)),
                const SizedBox(height: 14),
                if (_busy)
                  const ShimmerList(rows: 3)
                else ...[
                  Text(
                    widget.server.isEmpty
                        ? 'Opening channel ${widget.roomId} on your current server.'
                        : 'Server: ${widget.server}\nChannel: ${widget.roomId}',
                    style: AppTypography.body(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!,
                        style: AppTypography.caption(color: colors.red)),
                  ],
                  const SizedBox(height: 18),
                  if (_error == null)
                    PixelButton.label(
                      label: 'JOIN AGAIN',
                      color: colors.accent,
                      textColor: colors.card,
                      onTap: _tryJoin,
                    )
                  else
                    PixelButton.label(
                      label: 'SIGN IN TO THIS SERVER',
                      color: colors.accent,
                      textColor: colors.card,
                      onTap: _signIn,
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
