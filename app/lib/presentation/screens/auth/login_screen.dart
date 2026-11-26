import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../api.dart';
import '../../../build_config.dart';
import '../../../core/core.dart';
import '../../providers/app_providers.dart';
import '../../providers/chat_invites.dart';
import '../../providers/session_actions.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _userFocus = FocusNode();
  final _passFocus = FocusNode();
  bool _loading = false;
  String? _error;

  final _serverFocus = FocusNode();
  late final TextEditingController _serverCtrl;

  @override
  void initState() {
    super.initState();
    // An invite link can prefill the server; otherwise use the build default.
    _serverCtrl = TextEditingController(
      text: ref.read(serverPrefillProvider) ?? initialServerUrl,
    );
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _serverCtrl.dispose();
    _userFocus.dispose();
    _passFocus.dispose();
    _serverFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final user = _userCtrl.text.trim();
    final pass = _passCtrl.text;
    final server = _serverCtrl.text.trim();
    if (user.isEmpty || pass.isEmpty) {
      setState(() => _error = 'error: username and password required');
      return;
    }
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      if (server.isNotEmpty) {
        // Real backend login (Music Lab server)
        final api = ServerApi(server);
        await api.login(user, pass);
        final library = await api.library();
        List<Map<String, dynamic>> playlists = const [];
        try {
          playlists = await api.playlists();
        } catch (_) {
          // playlists endpoint may be unavailable; continue with library
        }
        await saveSession(
          ref,
          api: api,
          username: user,
          account: api.account ??
              ServerAccount(
                id: 0,
                username: user,
                role: 'user',
                isAdmin: false,
                active: true,
              ),
          library: library,
          playlists: playlists,
        );
      } else {
        // Mock/demo mode
        await Future<void>.delayed(const Duration(milliseconds: 500));
        ref.read(backendSessionProvider.notifier).state = null;
        await clearPersistedSession();
      }
      if (!mounted) return;
      ref.read(pixelUsernameProvider.notifier).state = user;
      ref.read(pixelAuthProvider.notifier).state = true;
      final invite = await takePendingChatInvite();
      if (!mounted) return;
      if (invite != null &&
          (invite.server.isEmpty || sameServer(invite.server, server))) {
        context.go(invite.route);
      } else {
        context.go('/');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'error: ${e.toString()}');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _guest() {
    ref.read(pixelUsernameProvider.notifier).state = 'guest';
    ref.read(pixelAuthProvider.notifier).state = true;
    context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const mode = 'login';
    return Scaffold(
      body: GridBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('user@aesthetic ~ \$ auth --mode=$mode',
                        style: AppTypography.prompt(color: colors.green)),
                    const SizedBox(height: 8),
                    Text(
                      'authenticate to stream your Music Lab library.',
                      style: AppTypography.caption(),
                    ),
                    const SizedBox(height: 16),
                    PixelCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(
                                  color: colors.cardElevated,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: colors.accent, width: 3),
                                ),
                                child: Icon(PhosphorIconsFill.lockKey,
                                    color: colors.accent, size: 26),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('MUSIC LAB ACCESS',
                                        style: AppTypography.label(
                                            color: colors.textSecondary)),
                                    const SizedBox(height: 4),
                                    Text('terminal auth v1',
                                        style: AppTypography.caption(
                                            color: colors.purple)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          _Field(
                            label: 'username',
                            hint: 'enter handle',
                            controller: _userCtrl,
                            focusNode: _userFocus,
                            icon: PhosphorIconsRegular.user,
                            textInputAction: TextInputAction.next,
                            onSubmitted: (_) => _passFocus.requestFocus(),
                          ),
                          const SizedBox(height: 12),
                          _Field(
                            label: 'password',
                            hint: '••••••••',
                            controller: _passCtrl,
                            focusNode: _passFocus,
                            icon: PhosphorIconsRegular.key,
                            obscure: true,
                            textInputAction: TextInputAction.next,
                            onSubmitted: (_) => _serverFocus.requestFocus(),
                          ),
                          const SizedBox(height: 12),
                          _Field(
                            label: isHostedBuild ? 'server' : 'your server',
                            hint: serverFieldHint,
                            controller: _serverCtrl,
                            focusNode: _serverFocus,
                            icon: PhosphorIconsRegular.hardDrives,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _submit(),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            Text(_error!,
                                style:
                                    AppTypography.caption(color: colors.red)),
                          ],
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: PixelButton.label(
                                  label: _loading ? '...' : 'LOGIN',
                                  color: colors.cardElevated,
                                  borderColor: colors.accent,
                                  textColor: colors.accent,
                                  onTap: _loading ? null : _submit,
                                ),
                              ),
                              const SizedBox(width: 10),
                              PixelButton.icon(
                                icon: PhosphorIconsBold.arrowRight,
                                onTap: _loading ? null : _submit,
                                color: colors.accent,
                                borderColor: colors.border,
                                iconColor: colors.card,
                                size: 44,
                                iconSize: 20,
                                tooltip: 'Submit',
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'accounts are created by the server admin',
                            textAlign: TextAlign.center,
                            style: AppTypography.caption(color: colors.cyan),
                          ),
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: _loading ? null : _guest,
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                'continue as guest →',
                                textAlign: TextAlign.center,
                                style: AppTypography.caption(
                                    color: colors.textSecondary),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ).animate().fadeIn(duration: 220.ms).slideY(
                          begin: 0.06,
                          end: 0,
                          duration: 240.ms,
                          curve: Curves.easeOutBack,
                        ),
                    const SizedBox(height: 14),
                    PixelCard(
                      padding: const EdgeInsets.all(12),
                      shadowOffset: const Offset(3, 3),
                      child: Row(
                        children: [
                          Icon(PhosphorIconsRegular.info,
                              color: colors.yellow, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Leave server blank for demo mode (mock data). Enter your Music Lab address and the account your admin gave you. Ask the admin to create one from Settings → MANAGE USERS.',
                              style: AppTypography.caption(),
                            ),
                          ),
                        ],
                      ),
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

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.hint,
    required this.controller,
    required this.focusNode,
    required this.icon,
    this.obscure = false,
    this.textInputAction,
    this.onSubmitted,
  });
  final String label;
  final String hint;
  final TextEditingController controller;
  final FocusNode focusNode;
  final IconData icon;
  final bool obscure;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTypography.label(color: colors.textSecondary)),
        const SizedBox(height: 6),
        AnimatedBuilder(
          animation: focusNode,
          builder: (context, _) {
            final focused = focusNode.hasFocus;
            return Container(
              decoration: BoxDecoration(
                color: colors.cardElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: focused ? colors.accent : colors.border,
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: colors.hardShadow,
                    offset: const Offset(3, 3),
                    blurRadius: 0,
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                children: [
                  Icon(icon,
                      size: 18,
                      color: focused ? colors.accent : colors.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      focusNode: focusNode,
                      obscureText: obscure,
                      textInputAction: textInputAction,
                      onSubmitted: onSubmitted,
                      style: AppTypography.mono(
                          size: 14, color: colors.textPrimary),
                      cursorColor: colors.accent,
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: hint,
                        hintStyle: AppTypography.mono(
                            size: 14, color: colors.textSecondary),
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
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
