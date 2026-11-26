import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import '../../../data/models/models.dart';
import '../../providers/app_providers.dart';

/// Parses a server `#RRGGBB` value, falling back safely for old profiles.
Color socialColor(String raw, Color fallback) {
  final hex = raw.trim().replaceFirst('#', '');
  if (hex.length != 6) return fallback;
  final value = int.tryParse(hex, radix: 16);
  if (value == null) return fallback;
  return Color(0xFF000000 | value);
}

/// Short relative timestamp, e.g. `now`, `4m`, `2h`, `Mon`.
String socialAgo(double epochSeconds) {
  if (epochSeconds <= 0) return '';
  final seconds = DateTime.now().millisecondsSinceEpoch / 1000 - epochSeconds;
  if (seconds < 45) return 'now';
  if (seconds < 3600) return '${(seconds / 60).round()}m';
  if (seconds < 86400) return '${(seconds / 3600).round()}h';
  if (seconds < 604800) return '${(seconds / 86400).round()}d';
  final date = DateTime.fromMillisecondsSinceEpoch(epochSeconds.toInt() * 1000);
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return days[date.weekday - 1];
}

/// Full timestamp for tooltips and message details.
String socialClock(double epochSeconds) {
  final date = DateTime.fromMillisecondsSinceEpoch(epochSeconds.toInt() * 1000);
  final hh = date.hour.toString().padLeft(2, '0');
  final mm = date.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

class PresenceDot extends StatelessWidget {
  const PresenceDot(this.presence,
      {super.key, this.online = false, this.size = 12});

  final String presence;
  final bool online;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = switch (presence) {
      'dnd' => colors.red,
      'away' => colors.yellow,
      'invisible' => colors.textSecondary,
      _ => online ? colors.green : colors.textSecondary,
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: colors.card, width: 2),
      ),
    );
  }
}

/// Avatar from the server (scoped media token in the URL) with a themed
/// initials fallback, so a profile still looks complete without an image.
class SocialAvatar extends ConsumerWidget {
  const SocialAvatar(
    this.profile, {
    super.key,
    this.size = 44,
    this.showPresence = true,
  });

  final SocialProfile profile;
  final double size;
  final bool showPresence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final accent = socialColor(profile.accent, colors.accent);
    final fallback = Container(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.20),
        borderRadius: BorderRadius.circular(context.style.radius(10)),
        border: Border.all(color: accent, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(
        profile.initials,
        style: AppTypography.label(color: accent),
      ),
    );

    Widget main = fallback;
    final api = ref.watch(socialApiProvider);
    final url = profile.avatarUrl;
    if (api != null && url.isNotEmpty) {
      // Only change the cache key when the image actually changes. Using
      // `last_seen` here re-downloaded the avatar on every poll.
      final base = api.avatarUri(profile.id);
      final uri = profile.avatarVersion.isEmpty
          ? base
          : base.replace(queryParameters: {
              ...base.queryParameters,
              'v': profile.avatarVersion,
            });
      // ArtworkImage supplies the same deterministic fallback plus disk
      // caching, so every avatar behaves like every other image in the app.
      main = ArtworkImage(
        label: '${profile.name} ${profile.username}',
        url: uri.toString(),
        size: size,
        borderRadius: BorderRadius.circular(context.style.radius(10)),
        cacheWidth: size > 80 ? 320 : 160,
      );
    }

    return SizedBox(
      width: size + (showPresence ? 8 : 0),
      height: size + (showPresence ? 8 : 0),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          main,
          if (showPresence)
            Positioned(
              right: -2,
              bottom: -2,
              child: PresenceDot(
                profile.presence,
                online: profile.online,
                size: 13,
              ),
            ),
        ],
      ),
    );
  }
}

/// Status line used on profile cards and member rows.
class StatusLine extends StatelessWidget {
  const StatusLine(this.profile, {super.key, this.maxLines = 1});

  final SocialProfile profile;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (!profile.statusLive) {
      return Text(
        'no status set',
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.caption(color: colors.textSecondary),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (profile.statusEmoji.isNotEmpty) ...[
          Text(profile.statusEmoji, style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            profile.statusText,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption(color: colors.textPrimary),
          ),
        ),
      ],
    );
  }
}

/// Common scaffold for all full-screen social pages (outside the tab shell).
class SocialScaffold extends StatelessWidget {
  const SocialScaffold({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
  });

  final String title;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      body: GridBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  children: [
                    PixelButton.icon(
                      icon: Icons.arrow_back,
                      size: 40,
                      iconSize: 20,
                      onTap: () => context.pop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('user@aesthetic ~ \$ $title',
                              style: AppTypography.prompt(color: colors.cyan)),
                          Text(title, style: AppTypography.title()),
                        ],
                      ),
                    ),
                    ...actions,
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class SocialLoading extends StatelessWidget {
  const SocialLoading({super.key, this.label = 'connecting...'});
  final String label;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const ShimmerList(rows: 3, art: true),
            const SizedBox(height: 4),
            Text(label, style: AppTypography.prompt()),
          ],
        ),
      );
}

class SocialError extends StatelessWidget {
  const SocialError(this.message, {super.key, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off, color: colors.red, size: 32),
            const SizedBox(height: 10),
            Text(message,
                textAlign: TextAlign.center,
                style: AppTypography.body(color: colors.textSecondary)),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              PixelButton.label(label: 'RETRY', onTap: onRetry),
            ],
          ],
        ),
      ),
    );
  }
}
