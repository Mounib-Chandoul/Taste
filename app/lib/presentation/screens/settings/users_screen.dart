import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../api.dart';
import '../../../core/core.dart';
import '../../providers/app_providers.dart';

/// Admin-only account management. Reached from Settings when the signed-in
/// account has the admin role.
class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  List<ServerAccount>? _users;
  String? _error;
  String? _message;
  bool _busy = false;

  ServerApi? get _api => ref.read(backendSessionProvider)?.api;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final api = _api;
    if (api == null) {
      setState(() => _error = 'Connect to a server to manage accounts.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final users = await api.users();
      if (!mounted) return;
      setState(() {
        _users = users;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    }
  }

  /// Runs a mutating call, reloads the list and reports the result.
  Future<void> _act(
      Future<void> Function(ServerApi api) action, String done) async {
    final api = _api;
    if (api == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await action(api);
      // A role change may affect the signed-in admin (including self-demotion).
      try {
        final fresh = await api.me();
        final current = ref.read(backendSessionProvider);
        if (current != null) {
          ref.read(backendSessionProvider.notifier).state =
              current.copyWith(account: fresh);
        }
      } catch (_) {}
      await _load();
      if (!mounted) return;
      setState(() => _message = done);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final short = isShortLandscape(context);
    final self = ref.watch(backendSessionProvider)?.account;

    return Scaffold(
      backgroundColor: colors.background,
      body: GridBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              pagePadding(context),
              short ? 8 : 16,
              pagePadding(context),
              24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    PixelButton.icon(
                      icon: PhosphorIconsBold.arrowLeft,
                      onTap: () => context.pop(),
                      size: 36,
                      iconSize: 18,
                      tooltip: 'Back',
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text('admin --users',
                          style: AppTypography.prompt(color: colors.cyan)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('ACCOUNT CONTROL',
                    style: AppTypography.label(color: colors.textSecondary)),
                const SizedBox(height: 6),
                Text(
                  'Create accounts, assign admins, disable access and reset '
                  'passwords. Each account keeps its own playlists.',
                  style: AppTypography.caption(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: PixelButton.label(
                        label: 'ADD USER',
                        onTap: _busy ? null : _addUser,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PixelButton.label(
                        label: 'MY PASSWORD',
                        color: colors.cardElevated,
                        borderColor: colors.border,
                        textColor: colors.textSecondary,
                        onTap: _busy ? null : _changeOwnPassword,
                      ),
                    ),
                  ],
                ),
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Text(_message!,
                      style: AppTypography.caption(color: colors.green)),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: AppTypography.caption(color: colors.red)),
                ],
                const SizedBox(height: 16),
                if (_busy && _users == null)
                  Text('Loading accounts...', style: AppTypography.caption())
                else if (_users != null && _users!.isEmpty)
                  Text('No accounts found.', style: AppTypography.caption())
                else
                  for (final user in _users ?? const <ServerAccount>[])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _UserCard(
                        user: user,
                        self: self,
                        busy: _busy,
                        onToggleActive: () => _act(
                          (api) async {
                            await api.updateUser(user.id, active: !user.active);
                          },
                          user.active
                              ? '${user.username} disabled'
                              : '${user.username} enabled',
                        ),
                        onToggleRole: () => _act(
                          (api) async {
                            await api.updateUser(
                              user.id,
                              role: user.isAdmin ? 'user' : 'admin',
                            );
                          },
                          user.isAdmin
                              ? '${user.username} is now a user'
                              : '${user.username} is now an admin',
                        ),
                        onResetPassword: () => _resetPassword(user),
                        onRevoke: () => _act(
                          (api) => api.revokeUserSessions(user.id),
                          '${user.username} sessions revoked',
                        ),
                        onDelete: () => _confirmDelete(user),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _addUser() async {
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    var role = 'user';
    final colors = context.colors;

    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: colors.card,
          title: Text('New account', style: AppTypography.title()),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _dialogField('username', usernameCtrl, false, colors),
              const SizedBox(height: 10),
              _dialogField('password (6+ chars)', passwordCtrl, true, colors),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PixelButton.label(
                      label: 'LISTENER',
                      selected: role == 'user',
                      color: role == 'user' ? colors.cardElevated : colors.card,
                      borderColor:
                          role == 'user' ? colors.accent : colors.border,
                      textColor:
                          role == 'user' ? colors.accent : colors.textSecondary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 7),
                      onTap: () => setDialogState(() => role = 'user'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PixelButton.label(
                      label: 'ADMIN',
                      selected: role == 'admin',
                      color:
                          role == 'admin' ? colors.cardElevated : colors.card,
                      borderColor:
                          role == 'admin' ? colors.accent : colors.border,
                      textColor: role == 'admin'
                          ? colors.accent
                          : colors.textSecondary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 7),
                      onTap: () => setDialogState(() => role = 'admin'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('CANCEL'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('CREATE'),
            ),
          ],
        ),
      ),
    );
    if (created != true || !mounted) return;

    final name = usernameCtrl.text.trim();
    final password = passwordCtrl.text;
    if (name.isEmpty || password.isEmpty) {
      setState(() => _error = 'Username and password are required');
      return;
    }
    await _act(
      (api) async {
        await api.createUser(username: name, password: password, role: role);
      },
      'Account $name created',
    );
  }

  Future<void> _resetPassword(ServerAccount user) async {
    final passwordCtrl = TextEditingController();
    final colors = context.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.card,
        title: Text('Reset ${user.username}', style: AppTypography.title()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('New password (6+ characters)',
                style: AppTypography.caption()),
            const SizedBox(height: 8),
            _dialogField('new password', passwordCtrl, true, colors),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('RESET'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final password = passwordCtrl.text;
    if (password.isEmpty) {
      setState(() => _error = 'Password is required');
      return;
    }
    await _act(
      (api) async {
        await api.updateUser(user.id, password: password, revokeSessions: true);
      },
      '${user.username} password reset',
    );
  }

  Future<void> _changeOwnPassword() async {
    final currentCtrl = TextEditingController();
    final nextCtrl = TextEditingController();
    final colors = context.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.card,
        title: Text('Change my password', style: AppTypography.title()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dialogField('current password', currentCtrl, true, colors),
            const SizedBox(height: 10),
            _dialogField('new password (6+ chars)', nextCtrl, true, colors),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('SAVE'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _act(
      (api) => api.changePassword(currentCtrl.text, nextCtrl.text),
      'Password updated',
    );
  }

  Future<void> _confirmDelete(ServerAccount user) async {
    final colors = context.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.card,
        title: Text('Delete ${user.username}?', style: AppTypography.title()),
        content: Text(
          'Removes the account, its sessions and its playlists.',
          style: AppTypography.caption(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _act(
      (api) => api.deleteUser(user.id),
      '${user.username} deleted',
    );
  }

  static Widget _dialogField(
    String label,
    TextEditingController controller,
    bool obscure,
    AppColors colors,
  ) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: AppTypography.mono(color: colors.textPrimary),
      cursorColor: colors.accent,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: AppTypography.caption(),
        filled: true,
        fillColor: colors.cardElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.accent, width: 2),
        ),
      ),
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.self,
    required this.busy,
    required this.onToggleActive,
    required this.onToggleRole,
    required this.onResetPassword,
    required this.onRevoke,
    required this.onDelete,
  });

  final ServerAccount user;
  final ServerAccount? self;
  final bool busy;
  final VoidCallback onToggleActive;
  final VoidCallback onToggleRole;
  final VoidCallback onResetPassword;
  final VoidCallback onRevoke;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isSelf = self?.id == user.id;
    final status = user.active ? 'active' : 'disabled';

    return PixelCard(
      padding: const EdgeInsets.all(12),
      radius: 10,
      shadowOffset: const Offset(3, 3),
      color: colors.cardElevated,
      borderColor: user.isAdmin ? colors.accent : colors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                user.isAdmin
                    ? PhosphorIconsFill.shieldCheck
                    : PhosphorIconsRegular.user,
                color: user.isAdmin ? colors.accent : colors.textSecondary,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.username,
                        style: AppTypography.body(color: colors.textPrimary)),
                    Text('$status · ${user.role}${isSelf ? ' · you' : ''}',
                        style: AppTypography.caption(
                            color: user.active ? colors.green : colors.yellow)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PixelButton.label(
                label: user.active ? 'DISABLE' : 'ENABLE',
                color: colors.card,
                borderColor: user.active ? colors.yellow : colors.green,
                textColor: user.active ? colors.yellow : colors.green,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                onTap: busy ? null : onToggleActive,
              ),
              PixelButton.label(
                label: user.isAdmin ? 'MAKE USER' : 'MAKE ADMIN',
                color: colors.card,
                borderColor: colors.border,
                textColor: colors.textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                onTap: busy ? null : onToggleRole,
              ),
              PixelButton.label(
                label: 'RESET PASSWORD',
                color: colors.card,
                borderColor: colors.border,
                textColor: colors.textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                onTap: busy ? null : onResetPassword,
              ),
              PixelButton.label(
                label: 'REVOKE',
                color: colors.card,
                borderColor: colors.border,
                textColor: colors.textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                onTap: busy ? null : onRevoke,
              ),
              if (!isSelf)
                PixelButton.label(
                  label: 'DELETE',
                  color: colors.card,
                  borderColor: colors.red,
                  textColor: colors.red,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  onTap: busy ? null : onDelete,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
