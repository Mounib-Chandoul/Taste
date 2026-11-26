import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/core.dart';
import '../../../data/mock/mock_data.dart';
import '../../../data/models/models.dart';
import '../../../domain/audio/audio_player_service.dart';
import '../../providers/app_providers.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(currentUserProvider);
    final recentAsync = ref.watch(recentlyPlayedProvider);
    final madeAsync = ref.watch(madeForYouProvider);

    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final isWide = w >= Breakpoints.tablet;
      final isTablet = w >= Breakpoints.phone && w < Breakpoints.tablet;
      final short = isShortLandscape(context);
      final pad = EdgeInsets.fromLTRB(
        pagePadding(context),
        short ? 8 : 16,
        pagePadding(context),
        short ? 8 : (isPhone(context) ? 20 : 8),
      );

      final user = userAsync.asData?.value;
      final recent = recentAsync.asData?.value ?? const <Track>[];
      final madeForYou = madeAsync.asData?.value ?? const <Playlist>[];

      // Portrait bento stacks do not fit a landscape phone's height. Two
      // independent columns keep every card reachable without tall scrolling.
      if (short) {
        return Padding(
          padding: pad,
          child: _LandscapeBento(
            user: user,
            recent: recent,
            madeForYou: madeForYou,
          ),
        );
      }

      Widget content;
      if (isWide) {
        content = _WideBento(
          user: user,
          recent: recent,
          madeForYou: madeForYou,
        );
      } else if (isTablet) {
        content = _TabletBento(
          user: user,
          recent: recent,
          madeForYou: madeForYou,
        );
      } else {
        content = _PhoneBento(
          user: user,
          recent: recent,
          madeForYou: madeForYou,
        );
      }

      return SingleChildScrollView(
        padding: pad,
        child: content,
      );
    });
  }
}

class _PhoneBento extends StatelessWidget {
  const _PhoneBento(
      {this.user, required this.recent, required this.madeForYou});
  final UserProfile? user;
  final List<Track> recent;
  final List<Playlist> madeForYou;

  @override
  Widget build(BuildContext context) {
    final gap = _homeGap(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _stagger([
        const _TerminalHeader(
          prompt: 'user@aesthetic ~ \$ dashboard',
          subtitle: 'good evening. your grid is humming.',
        ),
        SizedBox(height: gap),
        _PhonePair(
          first: _ProfileCard(user: user),
          second: const _ClockCard(),
        ),
        SizedBox(height: gap),
        const _NowPlayingCard(),
        SizedBox(height: gap),
        const _VolumeCard(),
        SizedBox(height: gap),
        const _QuickLinksCard(),
        SizedBox(height: gap),
        const _QuoteCard(),
        SizedBox(height: gap),
        _RecentlyPlayedCard(tracks: recent),
        SizedBox(height: gap),
        _MadeForYouCard(playlists: madeForYou),
        const SizedBox(height: 16),
      ]),
    );
  }
}

/// Sideways-phone layout: two narrow columns that scroll independently so
/// the page fits the limited vertical space without clipping controls.
class _LandscapeBento extends StatelessWidget {
  const _LandscapeBento({
    this.user,
    required this.recent,
    required this.madeForYou,
  });

  final UserProfile? user;
  final List<Track> recent;
  final List<Playlist> madeForYou;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 3,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 8),
            children: [
              const _NowPlayingCard(),
              const SizedBox(height: 6),
              _RecentlyPlayedCard(tracks: recent),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 8),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _ProfileCard(user: user)),
                  const SizedBox(width: 6),
                  const Expanded(child: _ClockCard()),
                ],
              ),
              const SizedBox(height: 6),
              const _VolumeCard(),
              const SizedBox(height: 6),
              const _QuickLinksCard(),
              const SizedBox(height: 6),
              _MadeForYouCard(playlists: madeForYou),
            ],
          ),
        ),
      ],
    );
  }
}

/// Two equal cards on a normal phone, stacked on very narrow screens so the
/// content never gets squeezed into an unreadable, off-centre column.
class _PhonePair extends StatelessWidget {
  const _PhonePair({required this.first, required this.second});
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    final gap = _homeGap(context);
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 360) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            SizedBox(height: gap),
            second,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          SizedBox(width: gap),
          Expanded(child: second),
        ],
      );
    });
  }
}

class _TabletBento extends StatelessWidget {
  const _TabletBento(
      {this.user, required this.recent, required this.madeForYou});
  final UserProfile? user;
  final List<Track> recent;
  final List<Playlist> madeForYou;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _stagger([
        const _TerminalHeader(
          prompt: 'user@aesthetic ~ \$ dashboard',
          subtitle: 'bento grid online. tap a card to dive in.',
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: _ProfileCard(user: user)),
            const SizedBox(width: 12),
            const Expanded(flex: 2, child: _ClockCard()),
            const SizedBox(width: 12),
            const Expanded(flex: 2, child: _QuickLinksCard()),
          ],
        ),
        const SizedBox(height: 12),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: _NowPlayingCard()),
            SizedBox(width: 12),
            Expanded(flex: 2, child: _VolumeCard()),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: _RecentlyPlayedCard(tracks: recent)),
            const SizedBox(width: 12),
            const Expanded(flex: 2, child: _QuoteCard()),
          ],
        ),
        const SizedBox(height: 12),
        _MadeForYouCard(playlists: madeForYou),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class _WideBento extends StatelessWidget {
  const _WideBento({this.user, required this.recent, required this.madeForYou});
  final UserProfile? user;
  final List<Track> recent;
  final List<Playlist> madeForYou;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _stagger([
        const _TerminalHeader(
          prompt: 'user@aesthetic ~ \$ dashboard --wide',
          subtitle: 'desktop rice mode. all widgets docked.',
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 4,
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: _ProfileCard(user: user)),
                      const SizedBox(width: 12),
                      const Expanded(flex: 2, child: _ClockCard()),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const _NowPlayingCard(),
                  const SizedBox(height: 12),
                  _RecentlyPlayedCard(tracks: recent),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              flex: 2,
              child: Column(
                children: [
                  _VolumeCard(),
                  SizedBox(height: 12),
                  _QuickLinksCard(),
                  SizedBox(height: 12),
                  _QuoteCard(),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _MadeForYouCard(playlists: madeForYou),
        const SizedBox(height: 24),
      ]),
    );
  }
}

List<Widget> _stagger(List<Widget> children) {
  return [
    for (var i = 0; i < children.length; i++)
      children[i]
          .animate()
          .fadeIn(delay: (16 * i).ms, duration: 180.ms, curve: Curves.easeOut)
          .slideY(
            begin: 0.03,
            end: 0,
            delay: (16 * i).ms,
            duration: 180.ms,
            curve: Curves.easeOut,
          ),
  ];
}

class _TerminalHeader extends StatelessWidget {
  const _TerminalHeader({required this.prompt, required this.subtitle});
  final String prompt;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(prompt, style: AppTypography.prompt(color: colors.green)),
        const SizedBox(height: 4),
        Text(subtitle, style: AppTypography.caption()),
      ],
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({this.user});
  final UserProfile? user;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final u = user;
    final compact = _compactHome(context);
    final avatar = fitOnPhone(context, compact ? 46 : 58, minFactor: 0.72);
    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      child: Row(
        children: [
          Container(
            width: avatar,
            height: avatar,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.accent, width: compact ? 2 : 3),
              color: colors.cardElevated,
            ),
            clipBehavior: Clip.antiAlias,
            child: u == null
                ? Icon(PhosphorIconsRegular.user,
                    color: colors.textSecondary, size: compact ? 20 : 24)
                : CachedNetworkImage(
                    imageUrl: u.avatarUrl,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => Icon(PhosphorIconsRegular.user,
                        color: colors.textSecondary),
                  ),
          ),
          SizedBox(width: compact ? 8 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  u?.username ?? 'listener',
                  style: compact
                      ? AppTypography.pixel(
                          size: 12, color: colors.textPrimary, height: 1.2)
                      : AppTypography.title(color: colors.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: compact ? 2 : 4),
                Text(
                  u?.handle ?? '@guest',
                  style: AppTypography.caption(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: compact ? 4 : 6),
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: compact ? 6 : 8, vertical: compact ? 2 : 3),
                  decoration: BoxDecoration(
                    color: colors.cardElevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.border, width: 2),
                  ),
                  child: Text('ONLINE',
                      style: AppTypography.label(color: colors.green)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ClockCard extends StatefulWidget {
  const _ClockCard();

  @override
  State<_ClockCard> createState() => _ClockCardState();
}

class _ClockCardState extends State<_ClockCard> {
  late DateTime _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hh = _now.hour.toString().padLeft(2, '0');
    final mm = _now.minute.toString().padLeft(2, '0');
    final blink = _now.second.isEven ? ':' : ' ';
    const months = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC'
    ];
    const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final date =
        '${days[_now.weekday - 1]} ${_now.day} ${months[_now.month - 1]}';

    final compact = _compactHome(context);
    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('user@aesthetic ~ \$ clock',
              style: AppTypography.prompt(color: colors.cyan)),
          SizedBox(height: compact ? 6 : 10),
          FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text(
              '$hh$blink$mm',
              style: compact
                  ? AppTypography.pixel(
                      size: 22, color: colors.textPrimary, height: 1.1)
                  : AppTypography.display(color: colors.textPrimary),
            ),
          ),
          SizedBox(height: compact ? 4 : 6),
          Text(
            date,
            style: AppTypography.caption(color: colors.purple),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _NowPlayingCard extends ConsumerWidget {
  const _NowPlayingCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final audio = ref.watch(audioPlayerServiceProvider);
    final snap = ref.watch(audioSnapshotProvider).asData?.value ?? audio.state;
    final track = snap.currentTrack;
    final compact = _compactHome(context);
    final art = fitOnPhone(context, compact ? 68 : 92, minFactor: 0.62);
    final ctrl = compact ? 32.0 : 36.0;
    final gap = compact ? 4.0 : 8.0;

    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      onTap: track == null ? null : () => context.push('/now-playing'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('user@aesthetic ~ \$ now_playing',
              style: AppTypography.prompt(color: colors.green)),
          SizedBox(height: compact ? 6 : 12),
          if (track == null)
            Row(
              children: [
                Icon(PhosphorIconsRegular.musicNotesSimple,
                    color: colors.textSecondary, size: compact ? 26 : 32),
                SizedBox(width: compact ? 8 : 12),
                Expanded(
                  child: Text(
                    'Nothing playing. Pick a track to start the vibe.',
                    style: compact
                        ? AppTypography.caption(color: colors.textSecondary)
                        : AppTypography.body(color: colors.textSecondary),
                  ),
                ),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Hero(
                  tag: 'home-art-${track.id}',
                  child: Container(
                    width: art,
                    height: art,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(compact ? 8 : 12),
                      border: Border.all(
                          color: colors.border, width: compact ? 2 : 3),
                      color: colors.cardElevated,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: CachedNetworkImage(
                      imageUrl: track.albumArtUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Icon(
                          PhosphorIconsRegular.musicNotes,
                          color: colors.textSecondary),
                    ),
                  ),
                ),
                SizedBox(width: compact ? 10 : 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: compact ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: compact
                            ? AppTypography.pixel(
                                size: 12,
                                color: colors.textPrimary,
                                height: 1.2)
                            : AppTypography.title(color: colors.textPrimary),
                      ),
                      SizedBox(height: compact ? 2 : 4),
                      Text(
                        track.artist,
                        style: AppTypography.caption(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(height: compact ? 6 : 10),
                      _PixelProgressBar(
                          progress: snap.progress, compact: compact),
                      SizedBox(height: compact ? 6 : 10),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PixelButton.icon(
                              icon: PhosphorIconsBold.shuffle,
                              onTap: () => audio.toggleShuffle(),
                              size: ctrl,
                              iconSize: compact ? 14 : 16,
                              selected: snap.shuffle,
                              iconColor: snap.shuffle
                                  ? colors.accent
                                  : colors.textSecondary,
                              borderColor:
                                  snap.shuffle ? colors.accent : colors.border,
                            ),
                            SizedBox(width: gap),
                            PixelButton.icon(
                              icon: PhosphorIconsBold.skipBack,
                              onTap: () => audio.previous(),
                              size: ctrl,
                              iconSize: compact ? 14 : 16,
                            ),
                            SizedBox(width: gap),
                            PixelButton.icon(
                              icon: snap.playing
                                  ? PhosphorIconsFill.pause
                                  : PhosphorIconsFill.play,
                              onTap: () => audio.togglePlayPause(),
                              size: compact ? 36 : 40,
                              iconSize: compact ? 16 : 18,
                              color: colors.cardElevated,
                              borderColor: colors.accent,
                              iconColor: colors.accent,
                            ),
                            SizedBox(width: gap),
                            PixelButton.icon(
                              icon: PhosphorIconsBold.skipForward,
                              onTap: () => audio.next(),
                              size: ctrl,
                              iconSize: compact ? 14 : 16,
                            ),
                            SizedBox(width: gap),
                            _RepeatButton(
                              mode: snap.repeatMode,
                              onTap: audio.cycleRepeat,
                              compact: compact,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RepeatButton extends StatelessWidget {
  const _RepeatButton({
    required this.mode,
    required this.onTap,
    this.compact = false,
  });
  final RepeatMode mode;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = mode != RepeatMode.off;
    return PixelButton.icon(
      icon: mode == RepeatMode.one
          ? PhosphorIconsBold.repeatOnce
          : PhosphorIconsBold.repeat,
      onTap: onTap,
      size: compact ? 32 : 36,
      iconSize: compact ? 14 : 16,
      selected: active,
      iconColor: active ? colors.accent : colors.textSecondary,
      borderColor: active ? colors.accent : colors.border,
    );
  }
}

class _PixelProgressBar extends StatelessWidget {
  const _PixelProgressBar({required this.progress, this.compact = false});
  final double progress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final fill = (w * progress.clamp(0.0, 1.0));
      return Container(
        height: compact ? 7 : 10,
        decoration: BoxDecoration(
          color: colors.cardElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colors.border, width: compact ? 1.5 : 2),
        ),
        alignment: Alignment.centerLeft,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.linear,
          width: fill,
          decoration: BoxDecoration(
            color: colors.accent,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      );
    });
  }
}

class _VolumeCard extends ConsumerWidget {
  const _VolumeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final audio = ref.watch(audioPlayerServiceProvider);
    final snap = ref.watch(audioSnapshotProvider).asData?.value ?? audio.state;
    final vol = snap.volume;
    final compact = _compactHome(context);

    Widget ring() => RingProgress(
          value: vol,
          size: compact ? 66 : fitOnPhone(context, 92, minFactor: 0.66),
          strokeWidth: compact ? 7 : 10,
          color: colors.purple,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PhosphorIconsFill.speakerHigh,
                  color: colors.textPrimary, size: compact ? 16 : 20),
              SizedBox(height: compact ? 1 : 2),
              Text('${(vol * 100).round()}%',
                  style: compact
                      ? AppTypography.pixel(size: 9, color: colors.textPrimary)
                      : AppTypography.caption(color: colors.textPrimary)),
            ],
          ),
        );

    Widget slider() => SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: colors.purple,
            inactiveTrackColor: colors.border,
            thumbColor: colors.purple,
            overlayColor: colors.purple.withValues(alpha: 0.16),
            trackHeight: 4,
          ),
          child: Slider(
            value: vol,
            min: 0,
            max: 1,
            onChanged: (v) => audio.setVolume(v),
          ),
        );

    Widget stepper() => Row(
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PixelButton.icon(
              icon: PhosphorIconsBold.minus,
              size: compact ? 30 : 34,
              iconSize: compact ? 14 : 16,
              tooltip: 'Volume down',
              onTap: () => audio.setVolume((vol - 0.1).clamp(0.0, 1.0)),
            ),
            SizedBox(width: compact ? 10 : 12),
            PixelButton.icon(
              icon: PhosphorIconsBold.plus,
              size: compact ? 30 : 34,
              iconSize: compact ? 14 : 16,
              tooltip: 'Volume up',
              onTap: () => audio.setVolume((vol + 0.1).clamp(0.0, 1.0)),
            ),
          ],
        );

    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      child: Column(
        children: [
          Text('VOLUME',
              style: AppTypography.label(color: colors.textSecondary)),
          SizedBox(height: compact ? 6 : 10),
          if (compact)
            Row(
              children: [
                ring(),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(height: 30, child: slider()),
                      stepper(),
                    ],
                  ),
                ),
              ],
            )
          else ...[
            ring(),
            const SizedBox(height: 6),
            slider(),
            stepper(),
          ],
        ],
      ),
    );
  }
}

class _QuickLinksCard extends StatelessWidget {
  const _QuickLinksCard();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final compact = _compactHome(context);
    final icons = <String, IconData>{
      'github': PhosphorIconsRegular.githubLogo,
      'discord': PhosphorIconsRegular.discordLogo,
    };
    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('QUICK LINKS',
              style: AppTypography.label(color: colors.textSecondary)),
          SizedBox(height: compact ? 6 : 10),
          Wrap(
            spacing: compact ? 12 : 14,
            runSpacing: compact ? 6 : 10,
            children: [
              for (final link in MockData.quickLinks)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PixelButton.icon(
                      icon: icons[link.icon] ?? PhosphorIconsRegular.link,
                      tooltip: link.label,
                      size: compact ? 38 : 44,
                      iconSize: compact ? 17 : 20,
                      iconColor: colors.accentCycle[
                          link.colorIndex % colors.accentCycle.length],
                      borderColor: colors.accentCycle[
                              link.colorIndex % colors.accentCycle.length]
                          .withValues(alpha: 0.7),
                      onTap: () => openQuickLink(
                        context,
                        label: link.label,
                        value: link.value,
                        copyOnly: link.copyOnly,
                      ),
                    ),
                    SizedBox(height: compact ? 3 : 4),
                    Text(
                      link.label,
                      style: AppTypography.caption(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuoteCard extends StatelessWidget {
  const _QuoteCard();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final compact = _compactHome(context);
    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('MOOD / QUOTE',
              style: AppTypography.label(color: colors.textSecondary)),
          SizedBox(height: compact ? 6 : 10),
          Text(
            MockData.quoteOfDay,
            maxLines: compact ? 2 : null,
            overflow: compact ? TextOverflow.ellipsis : null,
            style: AppTypography.mono(
              size: compact ? 12 : 13,
              color: colors.textPrimary,
              fontStyle: FontStyle.italic,
              height: compact ? 1.35 : 1.5,
            ),
          ),
          SizedBox(height: compact ? 4 : 8),
          Text('— system.log',
              style: AppTypography.caption(color: colors.yellow)),
        ],
      ),
    );
  }
}

class _RecentlyPlayedCard extends ConsumerWidget {
  const _RecentlyPlayedCard({required this.tracks});
  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final audio = ref.watch(audioPlayerServiceProvider);
    final compact = _compactHome(context);
    final shown = compact ? tracks.take(3).toList() : tracks;
    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('user@aesthetic ~ \$ recently_played',
              style: AppTypography.prompt(color: colors.blue)),
          SizedBox(height: compact ? 6 : 10),
          if (tracks.isEmpty)
            Text('No history yet.', style: AppTypography.caption())
          else
            for (var i = 0; i < shown.length; i++)
              _TrackRow(
                track: shown[i],
                compact: compact,
                onTap: () => audio.playTrack(shown[i], queue: shown, index: i),
              ),
        ],
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.track,
    required this.onTap,
    this.compact = false,
  });
  final Track track;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final art = compact ? 34.0 : 40.0;
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 6 : 8),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(10),
        child: Row(
          children: [
            Container(
              width: art,
              height: art,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.border, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: CachedNetworkImage(
                imageUrl: track.albumArtUrl,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) =>
                    Container(color: colors.cardElevated),
              ),
            ),
            SizedBox(width: compact ? 8 : 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: compact
                          ? AppTypography.caption(color: colors.textPrimary)
                          : AppTypography.body(color: colors.textPrimary)),
                  Text(track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption()),
                ],
              ),
            ),
            Text(_fmt(track.duration), style: AppTypography.caption()),
          ],
        ),
      ),
    );
  }
}

class _MadeForYouCard extends StatelessWidget {
  const _MadeForYouCard({required this.playlists});
  final List<Playlist> playlists;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final compact = _compactHome(context);
    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('MADE FOR YOU',
              style: AppTypography.label(color: colors.textSecondary)),
          SizedBox(height: compact ? 6 : 10),
          if (playlists.isEmpty)
            Text('Refreshing picks...', style: AppTypography.caption())
          else
            SizedBox(
              height: compact ? 126 : 168,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: playlists.length,
                separatorBuilder: (_, __) => SizedBox(width: compact ? 8 : 12),
                itemBuilder: (context, i) => _PlaylistTile(
                  playlist: playlists[i],
                  compact: compact,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({required this.playlist, this.compact = false});
  final Playlist playlist;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      radius: 12,
      shadowOffset: const Offset(4, 4),
      onTap: () => context.push('/playlist/${playlist.id}'),
      child: SizedBox(
        width: compact ? 118 : 140,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: compact ? 72 : 96,
              width: double.infinity,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: colors.border, width: 2),
                ),
              ),
              child: CachedNetworkImage(
                imageUrl: playlist.coverUrl,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) =>
                    Container(color: colors.cardElevated),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(compact ? 6 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    playlist.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label(color: colors.textPrimary),
                  ),
                  SizedBox(height: compact ? 1 : 2),
                  Text(
                    playlist.description,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Phone portrait and sideways phones use the denser widget sizing. Tablets
/// and monitors keep the larger original cards.
bool _compactHome(BuildContext context) =>
    isPhone(context) || isShortLandscape(context);

EdgeInsets _homeCardPadding(BuildContext context) =>
    EdgeInsets.all(_compactHome(context) ? 10 : 14);

double _homeGap(BuildContext context) => _compactHome(context) ? 8 : 12;

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}
