import 'dart:async';

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/core.dart';
import '../../../domain/audio/equalizer_service.dart';
import '../../../domain/audio/playback_settings_service.dart';
import '../../providers/app_providers.dart';
import '../../providers/session_actions.dart';
import '../../widgets/equalizer_sheet.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String? _syncMessage;
  bool _syncing = false;

  static const _sleepOptions = <int?>[null, 15, 30, 45, 60];
  static const _speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = ref.watch(themeControllerProvider);
    final accent = theme.accent;
    final audio = ref.watch(audioPlayerServiceProvider);
    final EqualizerService? eq =
        audio is EqualizerService ? audio as EqualizerService : null;
    final PlaybackSettingsService? speed = audio is PlaybackSettingsService
        ? audio as PlaybackSettingsService
        : null;
    final savedEq = ref.watch(equalizerSettingsProvider).value;
    final downloads = ref.watch(downloadsProvider).asData?.value ?? const [];
    final sleepTimer = ref.watch(sleepTimerControllerProvider);
    final playlistsAsync = ref.watch(playlistsProvider);
    final autoPlaylists = ref.watch(autoDownloadPlaylistsProvider);
    final autoService = ref.watch(autoDownloadServiceProvider);
    final isAdmin = ref.watch(isAdminProvider);
    final short = isShortLandscape(context);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        pagePadding(context),
        short ? 8 : 16,
        pagePadding(context),
        24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('user@aesthetic ~ \$ settings',
              style: AppTypography.prompt(color: colors.green)),
          if (!short) ...[
            const SizedBox(height: 4),
            Text('tweak the rice. changes apply live.',
                style: AppTypography.caption()),
          ],
          const SizedBox(height: 16),
          _Section(
            title: 'THEME',
            prompt: 'theme --preset ${theme.preset.name}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Complete dark palette', style: AppTypography.caption()),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in ThemePreset.values)
                      _PresetTile(
                        label: preset.label,
                        color: preset.palette.accent,
                        selected: theme.preset == preset,
                        onTap: () => ref
                            .read(themeControllerProvider.notifier)
                            .setPreset(preset),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('Accent color', style: AppTypography.caption()),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final c in AppColors.accentChoices)
                      _AccentSwatch(
                        color: c,
                        selected: c.toARGB32() == accent.toARGB32(),
                        onTap: () => ref
                            .read(themeControllerProvider.notifier)
                            .setAccent(c),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: colors.border, width: 2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('active accent · ${theme.preset.label}',
                          style: AppTypography.caption(color: accent)),
                    ),
                    PixelButton.label(
                      label: 'RESET',
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      onTap: () =>
                          ref.read(themeControllerProvider.notifier).reset(),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'EQUALIZER',
            prompt:
                'audio --eq ${eq != null && eq.equalizerEnabled ? 'on' : 'off'}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        eq == null || !eq.equalizerAvailable
                            ? 'Native equalizer is available on Android.'
                            : (eq.equalizerEnabled
                                ? 'Native equalizer is active.'
                                : 'Native equalizer is off.'),
                        style: AppTypography.caption(),
                      ),
                    ),
                    if (eq != null && eq.equalizerAvailable)
                      PixelButton.label(
                        label: eq.equalizerEnabled ? 'ON' : 'OFF',
                        selected: eq.equalizerEnabled,
                        color: eq.equalizerEnabled
                            ? colors.cardElevated
                            : colors.card,
                        borderColor:
                            eq.equalizerEnabled ? accent : colors.border,
                        textColor:
                            eq.equalizerEnabled ? accent : colors.textSecondary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        onTap: () async {
                          await eq.setEqualizerEnabled(!eq.equalizerEnabled);
                          if (mounted) setState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (savedEq != null && savedEq.gains.isNotEmpty)
                  Text(
                    'Saved curve: ${savedEq.gains.map((g) => g.toStringAsFixed(0)).join(' / ')} dB'
                    ' · boost ${savedEq.boostDb.toStringAsFixed(0)} dB',
                    style: AppTypography.caption(color: colors.textSecondary),
                  ),
                const SizedBox(height: 10),
                PixelButton.label(
                  label: 'OPEN EQUALIZER',
                  color: colors.cardElevated,
                  borderColor: accent,
                  textColor: accent,
                  onTap: () async {
                    if (eq == null) return;
                    await showEqualizerSheet(context, eq);
                    if (!mounted) return;
                    ref.invalidate(equalizerSettingsProvider);
                    setState(() {});
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'PLAYBACK',
            prompt:
                'player --speed ${speed?.playbackSpeed.toStringAsFixed(2) ?? '1.00'}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Playback speed (saved)', style: AppTypography.caption()),
                const SizedBox(height: 10),
                if (speed == null)
                  Text('Speed control is not available on this device.',
                      style: AppTypography.caption())
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in _speeds)
                        PixelButton.label(
                          label:
                              '${s.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}x',
                          selected: (speed.playbackSpeed - s).abs() < 0.01,
                          color: (speed.playbackSpeed - s).abs() < 0.01
                              ? colors.cardElevated
                              : colors.card,
                          borderColor: (speed.playbackSpeed - s).abs() < 0.01
                              ? accent
                              : colors.border,
                          textColor: (speed.playbackSpeed - s).abs() < 0.01
                              ? accent
                              : colors.textSecondary,
                          onTap: () async {
                            await speed.setPlaybackSpeed(s);
                            if (mounted) setState(() {});
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const _Section(
            title: 'MEDIA CONTROLS',
            prompt: 'notification --shade',
            child: _MediaControlsCard(),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'SLEEP TIMER',
            prompt: 'timer --sleep',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pause playback after a set duration. Keeps running after a restart.',
                  style: AppTypography.caption(),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in _sleepOptions)
                      PixelButton.label(
                        label: m == null ? 'OFF' : '${m}m',
                        selected: sleepTimer.durationMinutes == m,
                        color: sleepTimer.durationMinutes == m
                            ? colors.cardElevated
                            : colors.card,
                        borderColor: sleepTimer.durationMinutes == m
                            ? accent
                            : colors.border,
                        textColor: sleepTimer.durationMinutes == m
                            ? accent
                            : colors.textSecondary,
                        onTap: () {
                          final controller =
                              ref.read(sleepTimerControllerProvider.notifier);
                          if (m == null) {
                            unawaited(controller.cancel());
                          } else {
                            unawaited(
                                controller.schedule(Duration(minutes: m)));
                          }
                        },
                      ),
                  ],
                ),
                if (sleepTimer.active) ...[
                  const SizedBox(height: 12),
                  PixelCard(
                    padding: const EdgeInsets.all(12),
                    radius: 10,
                    shadowOffset: const Offset(3, 3),
                    color: colors.cardElevated,
                    borderColor: accent,
                    child: Row(
                      children: [
                        Icon(PhosphorIconsFill.timer, color: accent, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Stopping in ${_fmtRemaining(sleepTimer.remainingSeconds)}',
                            style:
                                AppTypography.body(color: colors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'LIBRARY',
            prompt: 'library --sync',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pick up tracks added on the PC without restarting the app.',
                  style: AppTypography.caption(),
                ),
                const SizedBox(height: 10),
                PixelButton.label(
                  label: 'SYNC LIBRARY',
                  onTap: () async {
                    await syncLibrary(ref);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Library checked')),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'OFFLINE PLAYLISTS',
            prompt: 'sync --wifi-only',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Selected playlists download automatically on Wi-Fi. '
                  'Cached tracks are skipped.',
                  style: AppTypography.caption(),
                ),
                const SizedBox(height: 10),
                if (autoService == null)
                  Text(
                    'Connect to a server to enable offline playlists.',
                    style: AppTypography.caption(color: colors.yellow),
                  )
                else
                  playlistsAsync.when(
                    loading: () => Text('Loading playlists...',
                        style: AppTypography.caption()),
                    error: (_, __) => Text('Could not load playlists.',
                        style: AppTypography.caption(color: colors.red)),
                    data: (playlists) {
                      if (playlists.isEmpty) {
                        return Text('No playlists on the server yet.',
                            style: AppTypography.caption());
                      }
                      return Column(
                        children: [
                          for (final playlist in playlists)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _AutoDownloadTile(
                                title: playlist.title,
                                subtitle: '${playlist.trackIds.length} tracks',
                                enabled: autoPlaylists.contains(playlist.id),
                                accent: accent,
                                onToggle: (value) => unawaited(
                                  ref
                                      .read(autoDownloadPlaylistsProvider
                                          .notifier)
                                      .setEnabled(playlist.id, value),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                const SizedBox(height: 10),
                PixelButton.label(
                  label: _syncing ? 'SYNCING...' : 'SYNC NOW',
                  onTap: _syncing || autoService == null
                      ? null
                      : () async {
                          setState(() {
                            _syncing = true;
                            _syncMessage = null;
                          });
                          final result = await autoService.run();
                          if (!mounted) return;
                          setState(() {
                            _syncing = false;
                            _syncMessage = result.toString();
                          });
                        },
                ),
                if (_syncMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(_syncMessage!,
                      style: AppTypography.caption(color: colors.green)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'STORAGE',
            prompt: 'du -sh ./offline',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${downloads.length} tracks cached for offline playback.',
                    style: AppTypography.caption()),
                const SizedBox(height: 10),
                PixelButton.label(
                  label: 'CLEAR DOWNLOADS',
                  color: colors.card,
                  borderColor: colors.red,
                  textColor: colors.red,
                  onTap: () async {
                    final service = ref.read(downloadServiceProvider);
                    if (service == null || downloads.isEmpty) return;
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        backgroundColor: colors.card,
                        title: Text('Clear downloads?',
                            style: AppTypography.title()),
                        content: Text(
                          'Removes ${downloads.length} cached tracks from this device.',
                          style: AppTypography.caption(),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, false),
                            child: const Text('CANCEL'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: const Text('CLEAR'),
                          ),
                        ],
                      ),
                    );
                    if (confirm != true || !mounted) return;
                    for (final item in downloads) {
                      await service.remove(item.trackId);
                    }
                    ref.invalidate(downloadsProvider);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Offline cache cleared')),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'ACCOUNT / SESSION',
            prompt: 'whoami && session --status',
            child: Builder(builder: (context) {
              final session = ref.watch(backendSessionProvider);
              final username = ref.watch(pixelUsernameProvider);
              final connected = session != null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Signed in as: $username',
                      style: AppTypography.body(color: colors.textPrimary)),
                  const SizedBox(height: 4),
                  Text(
                    connected ? 'Role: ${session.account.role}' : 'Role: demo',
                    style: AppTypography.caption(
                        color: isAdmin ? accent : colors.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    connected
                        ? 'Backend: ${session.api.base}'
                        : 'Mode: demo / mock data',
                    style: AppTypography.caption(
                        color: connected ? colors.green : colors.yellow),
                  ),
                  if (isAdmin) ...[
                    const SizedBox(height: 12),
                    PixelButton.label(
                      label: 'MANAGE USERS',
                      color: colors.cardElevated,
                      borderColor: accent,
                      textColor: accent,
                      onTap: () => context.go('/users'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: PixelButton.label(
                          label: connected ? 'DISCONNECT' : 'SWITCH / LOGIN',
                          color: colors.cardElevated,
                          borderColor: connected ? colors.red : accent,
                          textColor: connected ? colors.red : accent,
                          onTap: () async {
                            await signOut(ref);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'ABOUT / LINKS',
            prompt: 'cat ./about.txt',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Music Lab — Pixel Front End',
                    style: AppTypography.title()),
                const SizedBox(height: 6),
                Text(
                  'Self-hosted LAN streaming plus a built-in player for music '
                  'already on this device. No cloud account, no subscription.',
                  style: AppTypography.caption(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PixelButton.label(
                      label: 'GITHUB',
                      onTap: () => openQuickLink(
                        context,
                        label: 'GitHub',
                        value: 'https://github.com/Mounib-Chandoul',
                      ),
                    ),
                    PixelButton.label(
                      label: 'DISCORD: _osu_',
                      onTap: () => openQuickLink(
                        context,
                        label: 'Discord',
                        value: '_osu_',
                        copyOnly: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('v0.1.0-pixel',
                    style: AppTypography.caption(color: accent)),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  static String _fmtRemaining(int sec) {
    final m = sec ~/ 60;
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _MediaControlsCard extends ConsumerWidget {
  const _MediaControlsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final status = ref.watch(mediaNotificationPermissionProvider);

    return status.when(
      loading: () => Text('Checking notification permission...',
          style: AppTypography.caption()),
      error: (_, __) => Text('Could not check notification permission.',
          style: AppTypography.caption(color: colors.red)),
      data: (value) {
        final allowed = value == PermissionStatus.granted ||
            value == PermissionStatus.provisional;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  allowed
                      ? PhosphorIconsFill.checkCircle
                      : PhosphorIconsBold.warning,
                  color: allowed ? colors.green : colors.yellow,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    allowed
                        ? 'Shade controls are ready. Pull down from the top while music plays.'
                        : 'Allow notifications to control music from the shade while the app is closed.',
                    style: AppTypography.caption(
                        color: allowed ? colors.green : colors.yellow),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Pause, play, skip, and reopen Music Lab from the Android notification.',
              style: AppTypography.caption(),
            ),
            const SizedBox(height: 10),
            PixelButton.label(
              label: allowed
                  ? 'OPEN NOTIFICATION SETTINGS'
                  : 'ALLOW NOTIFICATIONS',
              color: colors.cardElevated,
              borderColor: allowed ? colors.border : colors.accent,
              textColor: allowed ? colors.textSecondary : colors.accent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              onTap: () async {
                if (allowed) {
                  await openAppSettings();
                  return;
                }
                await Permission.notification.request();
                if (context.mounted) {
                  ref.invalidate(mediaNotificationPermissionProvider);
                }
              },
            ),
          ],
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(
      {required this.title, required this.prompt, required this.child});
  final String title;
  final String prompt;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(prompt, style: AppTypography.prompt(color: colors.cyan)),
          const SizedBox(height: 6),
          Text(title, style: AppTypography.label(color: colors.textSecondary)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _AutoDownloadTile extends StatelessWidget {
  const _AutoDownloadTile({
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.accent,
    required this.onToggle,
  });

  final String title;
  final String subtitle;
  final bool enabled;
  final Color accent;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      radius: 10,
      shadowOffset: const Offset(2, 2),
      color: enabled ? colors.cardElevated : colors.card,
      borderColor: enabled ? accent : colors.border,
      onTap: () => onToggle(!enabled),
      child: Row(
        children: [
          Icon(
            enabled
                ? PhosphorIconsFill.downloadSimple
                : PhosphorIconsRegular.downloadSimple,
            color: enabled ? accent : colors.textSecondary,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: AppTypography.body(color: colors.textPrimary)),
                Text(subtitle, style: AppTypography.caption()),
              ],
            ),
          ),
          Icon(
            enabled
                ? PhosphorIconsFill.checkCircle
                : PhosphorIconsRegular.circle,
            color: enabled ? accent : colors.border,
            size: 20,
          ),
        ],
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colors.cardElevated : colors.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : colors.border,
            width: selected ? 3 : 2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: AppTypography.caption(
                color: selected ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch(
      {required this.color, required this.selected, required this.onTap});
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutBack,
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? colors.textPrimary : colors.border,
            width: selected ? 3 : 2,
          ),
          boxShadow: [
            BoxShadow(
              color: colors.hardShadow,
              offset: selected ? Offset.zero : const Offset(4, 4),
              blurRadius: 0,
            ),
          ],
        ),
        transform: selected
            ? Matrix4.translationValues(4.0, 4.0, 0.0)
            : Matrix4.identity(),
        child: selected
            ? Icon(PhosphorIconsBold.check, color: colors.card, size: 20)
            : null,
      ),
    );
  }
}
