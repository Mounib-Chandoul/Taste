import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/core.dart';
import '../../providers/app_providers.dart';
import 'social_widgets.dart';

/// A QR code contains only a server address, user id and username — never a
/// token, password or any other secret. The recipient still has to be signed
/// into their own account on their own server before sending the request.
String friendInvitePayload({
  required String server,
  required int id,
  required String username,
}) {
  return Uri(
    scheme: 'musiclab',
    host: 'add',
    queryParameters: {
      's': server,
      'id': '$id',
      'u': username,
    },
  ).toString();
}

class _ScannedInvite {
  const _ScannedInvite({
    required this.id,
    required this.username,
    required this.server,
    required this.serverMismatch,
  });

  final int id;
  final String username;
  final String server;
  final bool serverMismatch;
}

String _serverKey(String value) {
  var v = value.trim().toLowerCase();
  if (v.startsWith('https://')) v = v.substring(8);
  if (v.startsWith('http://')) v = v.substring(7);
  while (v.endsWith('/')) v = v.substring(0, v.length - 1);
  return v;
}

/// Accepts the full `musiclab://add?...` payload or just a numeric user id,
/// so a friend can also add someone by typing the short code manually.
_ScannedInvite? parseFriendInvite(String raw, String currentServer) {
  final text = raw.trim();
  final uri = Uri.tryParse(text);
  if (uri != null && uri.scheme == 'musiclab' && uri.host == 'add') {
    final id = int.tryParse(uri.queryParameters['id'] ?? '');
    final server = uri.queryParameters['s'] ?? '';
    // A full invite must carry its server, otherwise an ID from someone else's
    // server could silently be applied to the current one.
    if (id == null || id <= 0 || server.isEmpty) return null;
    return _ScannedInvite(
      id: id,
      username: uri.queryParameters['u'] ?? '',
      server: server,
      serverMismatch: _serverKey(server) != _serverKey(currentServer),
    );
  }
  final id = int.tryParse(text);
  if (id != null && id > 0) {
    return _ScannedInvite(
      id: id,
      username: '',
      server: '',
      serverMismatch: false,
    );
  }
  return null;
}

/// One screen for both sides of the QR handshake: show your code, or scan a
/// friend's. Reached from the Social header and your profile card.
class QrFriendScreen extends ConsumerStatefulWidget {
  const QrFriendScreen({super.key});

  @override
  ConsumerState<QrFriendScreen> createState() => _QrFriendScreenState();
}

class _QrFriendScreenState extends ConsumerState<QrFriendScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SocialScaffold(
      title: 'add friend',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              'No VPN, no cloud account. Just point both apps at the same '
              'server and swap a code.',
              style: AppTypography.caption(),
            ),
          ),
          TabBar(
            controller: _tabs,
            labelColor: colors.accent,
            unselectedLabelColor: colors.textSecondary,
            labelStyle: AppTypography.label(),
            unselectedLabelStyle: AppTypography.label(),
            indicatorColor: colors.accent,
            indicatorWeight: 3,
            tabs: const [
              Tab(text: 'MY CODE'),
              Tab(text: 'SCAN'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: const [
                _MyCodeTab(),
                _ScanTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MyCodeTab extends ConsumerWidget {
  const _MyCodeTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final session = ref.watch(backendSessionProvider);
    final people = ref.watch(socialPeopleProvider);
    final me = people.asData?.value?.me;
    final server = session?.api.base ?? '';

    if (session == null || me == null) {
      return SocialError(
        'Sign in to your server to create a friend code.',
        onRetry: () => ref.invalidate(socialPeopleProvider),
      );
    }

    final payload = friendInvitePayload(
      server: server,
      id: me.id,
      username: me.username,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        PixelCard(
          padding: const EdgeInsets.all(16),
          shadowOffset: const Offset(4, 4),
          borderColor: socialColor(me.accent, colors.accent),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SocialAvatar(me, size: 42, showPresence: false),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(me.name, style: AppTypography.title()),
                      Text('@${me.username}', style: AppTypography.caption()),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.all(
                      Radius.circular(context.style.radius(8))),
                ),
                child: QrImageView(
                  data: payload,
                  version: QrVersions.auto,
                  size: 220,
                  backgroundColor: Colors.white,
                  foregroundColor: colors.background,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Let a friend scan this, or send them the code below.',
                textAlign: TextAlign.center,
                style: AppTypography.caption(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PixelCard(
          padding: const EdgeInsets.all(12),
          shadowOffset: const Offset(3, 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('YOUR SHORT CODE',
                  style: AppTypography.label(color: colors.textSecondary)),
              const SizedBox(height: 6),
              SelectableText(
                '${me.id}',
                style: AppTypography.title(color: colors.accent),
              ),
              const SizedBox(height: 6),
              Text(
                'Server: $server',
                style: AppTypography.caption(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PixelButton.label(
          label: 'COPY INVITE CODE',
          color: colors.accent,
          textColor: colors.card,
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: payload));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Invite code copied')),
              );
            }
          },
        ),
      ],
    );
  }
}

class _ScanTab extends ConsumerStatefulWidget {
  const _ScanTab();

  @override
  ConsumerState<_ScanTab> createState() => _ScanTabState();
}

class _ScanTabState extends ConsumerState<_ScanTab> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  final TextEditingController _manual = TextEditingController();
  bool _handled = false;
  bool _sending = false;
  _ScannedInvite? _found;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _manual.dispose();
    super.dispose();
  }

  void _accept(String raw) {
    final session = ref.read(backendSessionProvider);
    if (session == null) {
      setState(() => _error = 'Sign in to your server first.');
      return;
    }
    final invite = parseFriendInvite(raw, session.api.base);
    if (invite == null) {
      setState(() => _error = 'That is not a Music Lab friend code.');
      return;
    }
    if (_handled) return;
    _handled = true;
    _controller.stop().catchError((_) {});
    setState(() {
      _found = invite;
      _error = null;
    });
  }

  Future<void> _send() async {
    final found = _found;
    final api = ref.read(socialApiProvider);
    if (found == null || api == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await api.friendRequest(found.id);
      if (!mounted) return;
      ref.invalidate(socialPeopleProvider);
      ref.invalidate(socialProfileProvider);
      ref.invalidate(friendsProvider);
      ref.invalidate(roomsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Friend request sent')),
      );
      context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not send request: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _scanAnother() async {
    try {
      await _controller.start();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _found = null;
      _handled = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final found = _found;

    if (found != null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          PixelCard(
            padding: const EdgeInsets.all(16),
            shadowOffset: const Offset(4, 4),
            borderColor: colors.accent,
            child: Column(
              children: [
                Icon(Icons.person_add_alt_1, size: 42, color: colors.accent),
                const SizedBox(height: 10),
                Text(
                  found.username.isEmpty
                      ? 'User #${found.id}'
                      : '@${found.username}',
                  style: AppTypography.title(),
                ),
                const SizedBox(height: 6),
                Text('Music Lab ID: ${found.id}',
                    style: AppTypography.caption()),
              ],
            ),
          ),
          if (found.serverMismatch) ...[
            const SizedBox(height: 12),
            PixelCard(
              padding: const EdgeInsets.all(12),
              shadowOffset: const Offset(3, 3),
              borderColor: colors.yellow,
              child: Text(
                'This code is for a different server (${found.server}). '
                'Switch servers before adding, or ask your friend for a code '
                'from this server.',
                style: AppTypography.caption(color: colors.yellow),
              ),
            ),
          ],
          const SizedBox(height: 18),
          PixelButton.label(
            label: 'SEND FRIEND REQUEST',
            color: colors.accent,
            textColor: colors.card,
            onTap: found.serverMismatch || _sending ? null : _send,
          ),
          const SizedBox(height: 10),
          PixelButton.label(
            label: 'SCAN ANOTHER',
            onTap: _scanAnother,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: ClipRRect(
              borderRadius:
                  BorderRadius.all(Radius.circular(context.style.radius(12))),
              child: kIsWeb
                  ? _ManualFallback(
                      message:
                          'Camera scanning is not available in the browser. '
                          'Ask your friend for their numeric code and enter '
                          'it below.',
                      controller: _manual,
                      error: _error,
                      onAdd: () => _accept(_manual.text),
                    )
                  : Stack(
                      children: [
                        MobileScanner(
                          controller: _controller,
                          onDetect: (capture) {
                            for (final barcode in capture.barcodes) {
                              final value = barcode.rawValue;
                              if (value != null && value.isNotEmpty) {
                                _accept(value);
                                return;
                              }
                            }
                          },
                          errorBuilder: (context, error) => _ManualFallback(
                            message: 'Camera unavailable '
                                '(${error.errorCode.name}). '
                                'Enter the numeric code below instead.',
                            controller: _manual,
                            error: _error,
                            onAdd: () => _accept(_manual.text),
                          ),
                        ),
                        Positioned(
                          right: 12,
                          bottom: 12,
                          child: PixelButton.icon(
                            icon: Icons.flashlight_on_outlined,
                            size: 44,
                            iconSize: 22,
                            color: colors.card,
                            onTap: () =>
                                _controller.toggleTorch().catchError((_) {}),
                            tooltip: 'Toggle torch',
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _ManualEntry(
              controller: _manual,
              error: _error,
              onAdd: () => _accept(_manual.text),
            ),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}

class _ManualFallback extends StatelessWidget {
  const _ManualFallback({
    required this.message,
    required this.controller,
    required this.error,
    required this.onAdd,
  });

  final String message;
  final TextEditingController controller;
  final String? error;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      color: colors.card,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.qr_code_scanner, size: 40, color: colors.accent),
          const SizedBox(height: 12),
          Text(message,
              textAlign: TextAlign.center, style: AppTypography.caption()),
          const SizedBox(height: 16),
          _ManualEntry(controller: controller, error: error, onAdd: onAdd),
        ],
      ),
    );
  }
}

class _ManualEntry extends StatelessWidget {
  const _ManualEntry({
    required this.controller,
    required this.error,
    required this.onAdd,
  });

  final TextEditingController controller;
  final String? error;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: AppTypography.body(),
          decoration: const InputDecoration(
            labelText: 'FRIEND ID',
            hintText: 'e.g. 3',
          ),
          onSubmitted: (_) => onAdd(),
        ),
        if (error != null) ...[
          const SizedBox(height: 6),
          Text(error!, style: AppTypography.caption(color: colors.red)),
        ],
        const SizedBox(height: 10),
        PixelButton.label(label: 'ADD BY ID', onTap: onAdd),
      ],
    );
  }
}
