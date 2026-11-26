import 'dart:async';

import 'package:flutter/gestures.dart';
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
import '../../widgets/track_artwork.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(currentUserProvider);
    final recentAsync = ref.watch(recentlyPlayedProvider);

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

      // Riverpod keeps cached data during refresh; only blank out the whole
      // page on a first load, never on every silent revalidation.
      if ((userAsync.isLoading && userAsync.asData == null) ||
          (recentAsync.isLoading && recentAsync.asData == null)) {
        return SingleChildScrollView(
          padding: pad,
          child: const ShimmerList(rows: 5),
        );
      }

      // Portrait bento stacks do not fit a landscape phone's height. Two
      // independent columns keep every card reachable without tall scrolling.
      if (short) {
        return Padding(
          padding: pad,
          child: _LandscapeBento(
            user: user,
            recent: recent,
          ),
        );
      }

      Widget content;
      if (isWide) {
        content = _WideBento(
          user: user,
          recent: recent,
        );
      } else if (isTablet) {
        content = _TabletBento(
          user: user,
          recent: recent,
        );
      } else {
        content = _PhoneBento(
          user: user,
          recent: recent,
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
  const _PhoneBento({this.user, required this.recent});
  final UserProfile? user;
  final List<Track> recent;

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
        const _ForYouCard(),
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
  });

  final UserProfile? user;
  final List<Track> recent;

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
              const SizedBox(height: 6),
              const _ForYouCard(),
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
  const _TabletBento({this.user, required this.recent});
  final UserProfile? user;
  final List<Track> recent;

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
        const _ForYouCard(),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class _WideBento extends StatelessWidget {
  const _WideBento({this.user, required this.recent});
  final UserProfile? user;
  final List<Track> recent;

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
                  const SizedBox(height: 12),
                  const _ForYouCard(),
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
            child: ArtworkImage(
              label: u?.username ?? 'listener',
              url: u?.avatarUrl,
              size: avatar,
              circle: true,
              cacheWidth: 160,
              icon: PhosphorIconsRegular.user,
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
                Container(
                  width: art,
                  height: art,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(compact ? 8 : 12),
                    border: Border.all(
                        color: colors.border, width: compact ? 2 : 3),
                    color: colors.cardElevated,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: TrackArtwork(
                    track: track,
                    size: art,
                    cacheWidth: 240,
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

/// Volume control reimagined as a tiny mixing desk: a clickable / draggable
/// LED fader, a scroll-wheel friendly meter, a mute dial and step buttons.
class _VolumeCard extends ConsumerStatefulWidget {
  const _VolumeCard();

  @override
  ConsumerState<_VolumeCard> createState() => _VolumeCardState();
}

class _VolumeCardState extends ConsumerState<_VolumeCard> {
  double _lastAudible = 0.8;

  void _set(double value) {
    final v = value.clamp(0.0, 1.0);
    if (v > 0) _lastAudible = v;
    ref.read(audioPlayerServiceProvider).setVolume(v);
  }

  void _toggleMute(double current) {
    if (current > 0) {
      _lastAudible = current;
      ref.read(audioPlayerServiceProvider).setVolume(0);
    } else {
      ref.read(audioPlayerServiceProvider).setVolume(_lastAudible);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final audio = ref.watch(audioPlayerServiceProvider);
    final snap = ref.watch(audioSnapshotProvider).asData?.value ?? audio.state;
    final vol = snap.volume;
    final compact = _compactHome(context);
    if (vol > 0) _lastAudible = vol;

    final icon = vol <= 0
        ? PhosphorIconsFill.speakerX
        : vol < 0.45
            ? PhosphorIconsFill.speakerLow
            : PhosphorIconsFill.speakerHigh;

    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('VOLUME',
                  style: AppTypography.label(color: colors.textSecondary)),
              const Spacer(),
              Text('LED FADER',
                  style: AppTypography.caption(color: colors.purple)),
            ],
          ),
          SizedBox(height: compact ? 8 : 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _VolumeFader(
                value: vol,
                compact: compact,
                onChanged: _set,
              ),
              SizedBox(width: compact ? 12 : 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: GestureDetector(
                        onTap: () => _toggleMute(vol),
                        child: RingProgress(
                          value: vol,
                          size: compact
                              ? 64
                              : fitOnPhone(context, 88, minFactor: 0.62),
                          strokeWidth: compact ? 7 : 9,
                          color: vol <= 0 ? colors.red : colors.purple,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(icon,
                                  color: vol <= 0
                                      ? colors.red
                                      : colors.textPrimary,
                                  size: compact ? 16 : 21),
                              SizedBox(height: compact ? 1 : 2),
                              Text('${(vol * 100).round()}%',
                                  style: compact
                                      ? AppTypography.pixel(
                                          size: 9, color: colors.textPrimary)
                                      : AppTypography.caption(
                                          color: colors.textPrimary)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: compact ? 8 : 12),
                    _VolumePixels(value: vol, onChanged: _set),
                    SizedBox(height: compact ? 8 : 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        PixelButton.icon(
                          icon: PhosphorIconsBold.minus,
                          size: compact ? 28 : 32,
                          iconSize: compact ? 14 : 16,
                          tooltip: 'Volume down',
                          onTap: () => _set(vol - 0.1),
                        ),
                        Expanded(
                          child: Text(
                            vol <= 0 ? 'MUTED' : 'TAP DIAL TO MUTE',
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption(
                                color: vol <= 0
                                    ? colors.red
                                    : colors.textSecondary),
                          ),
                        ),
                        PixelButton.icon(
                          icon: PhosphorIconsBold.plus,
                          size: compact ? 28 : 32,
                          iconSize: compact ? 14 : 16,
                          tooltip: 'Volume up',
                          onTap: () => _set(vol + 0.1),
                        ),
                      ],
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

/// Vertical LED fader. Tap anywhere on the rail, drag the handle, or scroll
/// the mouse wheel over it to change the volume.
class _VolumeFader extends StatelessWidget {
  const _VolumeFader({
    required this.value,
    required this.compact,
    required this.onChanged,
  });

  final double value;
  final bool compact;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final height = compact ? 76.0 : 112.0;
    final width = compact ? 30.0 : 40.0;
    const segments = 12;
    final lit = (value * segments).round();
    final thumbHeight = compact ? 12.0 : 15.0;
    final usable = height - thumbHeight - 8;
    final thumbTop = 4 + (1 - value) * usable;

    double fromPosition(double dy) =>
        ((1 - ((dy - 4) / usable)).clamp(0.0, 1.0));

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
          onChanged(value - event.scrollDelta.dy / 420);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) {
          HapticFeedback.selectionClick();
          onChanged(fromPosition(d.localPosition.dy));
        },
        onVerticalDragStart: (d) => onChanged(fromPosition(d.localPosition.dy)),
        onVerticalDragUpdate: (d) =>
            onChanged(fromPosition(d.localPosition.dy)),
        child: Semantics(
          label: 'Volume ${(value * 100).round()} percent',
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: colors.cardElevated,
              borderRadius:
                  BorderRadius.all(Radius.circular(context.style.radius(8))),
              border: Border.all(color: colors.border, width: 2),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = segments - 1; i >= 0; i--)
                      Container(
                        width: width - 12,
                        height: 3,
                        decoration: BoxDecoration(
                          color: segments - i - 1 < lit
                              ? colors.purple
                              : colors.border.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                  ],
                ),
                Positioned(
                  top: thumbTop,
                  child: Container(
                    width: width + 6,
                    height: thumbHeight,
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.all(
                          Radius.circular(context.style.radius(5))),
                      border: Border.all(color: colors.purple, width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal pixel meter. Clicking a segment sets the volume directly and
/// dragging across it scrubs, mirroring the vertical fader.
class _VolumePixels extends StatelessWidget {
  const _VolumePixels({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const count = 16;
    final lit = (value * count).round();
    return LayoutBuilder(builder: (context, constraints) {
      final total = constraints.maxWidth;
      double fromPosition(double dx) =>
          total <= 0 ? 0 : (dx / total).clamp(0.0, 1.0);

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) {
          HapticFeedback.selectionClick();
          onChanged(fromPosition(d.localPosition.dx));
        },
        onHorizontalDragStart: (d) =>
            onChanged(fromPosition(d.localPosition.dx)),
        onHorizontalDragUpdate: (d) =>
            onChanged(fromPosition(d.localPosition.dx)),
        child: SizedBox(
          height: 18,
          child: Row(
            children: [
              for (var i = 0; i < count; i++)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: i < lit
                          ? colors.purple
                          : colors.border.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    });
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

/// A real recommendation card: the server ranks tracks from this account's
/// play history (favorite artists/genres, then least-recently heard tracks).
class _ForYouCard extends ConsumerWidget {
  const _ForYouCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final async = ref.watch(recommendationsProvider);
    final audio = ref.watch(audioPlayerServiceProvider);
    final session = ref.watch(backendSessionProvider);
    final compact = _compactHome(context);
    final data = async.asData?.value;
    Map<String, dynamic>? map;
    if (data is Map) {
      map = Map<String, dynamic>.from(data as Map<dynamic, dynamic>);
    }
    final raw = map?['tracks'];
    final tracks = raw is List
        ? raw
            .whereType<num>()
            .map((e) => session?.repository.pixelTrackForRealId(e.toInt()))
            .whereType<Track>()
            .take(compact ? 3 : 5)
            .toList(growable: false)
        : <Track>[];
    final reason = (map?['reason'] as String?) ?? '';

    return PixelCard(
      padding: _homeCardPadding(context),
      shadowOffset: compact ? const Offset(4, 4) : const Offset(6, 6),
      borderColor: colors.accent.withValues(alpha: 0.55),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('user@aesthetic ~ \$ for_you',
              style: AppTypography.prompt(color: colors.accent)),
          SizedBox(height: compact ? 6 : 10),
          if (async.isLoading)
            const ShimmerList(rows: 3, art: true)
          else if (tracks.isEmpty)
            Text('Play a few songs and this card learns your taste.',
                style: AppTypography.caption())
          else ...[
            if (reason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(reason, style: AppTypography.caption()),
              ),
            for (var i = 0; i < tracks.length; i++)
              _TrackRow(
                track: tracks[i],
                compact: compact,
                onTap: () =>
                    audio.playTrack(tracks[i], queue: tracks, index: i),
              ),
          ],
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
              child: TrackArtwork(
                track: track,
                size: art,
                cacheWidth: 120,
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
