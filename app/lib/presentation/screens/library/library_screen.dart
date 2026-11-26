import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/core.dart';
import '../../../data/models/models.dart';
import '../../../data/services/local_music_service.dart';
import '../../providers/app_providers.dart';

/// Four ways to browse the same data. "Cards" is the detail-heavy layout;
/// "compact" is a dense row layout for large local libraries.
enum LibraryViewMode { grid, list, compact, cards }

extension LibraryViewModeX on LibraryViewMode {
  String get label => switch (this) {
        LibraryViewMode.grid => 'Grid',
        LibraryViewMode.list => 'List',
        LibraryViewMode.compact => 'Compact',
        LibraryViewMode.cards => 'Cards',
      };

  IconData get icon => switch (this) {
        LibraryViewMode.grid => PhosphorIconsBold.squaresFour,
        LibraryViewMode.list => PhosphorIconsBold.listBullets,
        LibraryViewMode.compact => PhosphorIconsBold.rows,
        LibraryViewMode.cards => PhosphorIconsBold.cards,
      };
}

/// Sorting is shared by every tab; each tab interprets "count" appropriately
/// (track count for playlists/albums, listeners for artists, length for songs).
enum LibrarySort { recommended, nameAsc, nameDesc, countDesc, artistAsc }

extension LibrarySortX on LibrarySort {
  String get label => switch (this) {
        LibrarySort.recommended => 'Recommended',
        LibrarySort.nameAsc => 'Name A-Z',
        LibrarySort.nameDesc => 'Name Z-A',
        LibrarySort.countDesc => 'Most tracks',
        LibrarySort.artistAsc => 'Artist A-Z',
      };
}

bool _matches(String query, String value) =>
    query.isEmpty || value.toLowerCase().contains(query.toLowerCase());

List<String> _playlistSamples(Playlist playlist, Map<String, Track> byId) =>
    playlist.trackIds
        .take(3)
        .map((id) => byId[id]?.title ?? 'Track $id')
        .toList(growable: false);

String _compactCount(int value) {
  if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}m';
  if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}k';
  return '$value';
}

class _AlbumItem {
  const _AlbumItem({
    required this.title,
    required this.artist,
    required this.artUrl,
    required this.tracks,
  });
  final String title;
  final String artist;
  final String artUrl;
  final List<Track> tracks;
}

class _ArtistInfo {
  const _ArtistInfo({
    required this.albums,
    required this.tracks,
    required this.topAlbums,
  });

  final int albums;
  final int tracks;
  final List<String> topAlbums;
}

/// Artists from the backend are album-derived, so enrich them with real album
/// counts and top releases instead of a bare name + placeholder subtitle.
_ArtistInfo _artistInfo(String name, List<_AlbumItem> albums) {
  final own = albums
      .where((a) => a.artist.toLowerCase() == name.toLowerCase())
      .toList();
  final top = [...own]
    ..sort((a, b) => b.tracks.length.compareTo(a.tracks.length));
  return _ArtistInfo(
    albums: own.length,
    tracks: own.fold<int>(0, (sum, a) => sum + a.tracks.length),
    topAlbums: top.take(3).map((a) => a.title).toList(growable: false),
  );
}

List<Playlist> _sortedPlaylists(
  List<Playlist> items,
  LibrarySort sort,
  String query,
) {
  final list = items
      .where((p) => _matches(query, '${p.title} ${p.description} ${p.owner}'))
      .toList();
  switch (sort) {
    case LibrarySort.nameAsc:
      list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    case LibrarySort.nameDesc:
      list.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
    case LibrarySort.countDesc:
      list.sort((a, b) => b.trackIds.length.compareTo(a.trackIds.length));
    case LibrarySort.artistAsc:
      list.sort(
          (a, b) => a.owner.toLowerCase().compareTo(b.owner.toLowerCase()));
    case LibrarySort.recommended:
      break;
  }
  return list;
}

List<Artist> _sortedArtists(
  List<Artist> items,
  LibrarySort sort,
  String query,
) {
  final list = items
      .where((a) => _matches(query, '${a.name} ${a.bio} ${a.genres.join(' ')}'))
      .toList();
  switch (sort) {
    case LibrarySort.nameAsc:
    case LibrarySort.artistAsc:
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    case LibrarySort.nameDesc:
      list.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
    case LibrarySort.countDesc:
    case LibrarySort.recommended:
      list.sort((a, b) => b.monthlyListeners.compareTo(a.monthlyListeners));
  }
  return list;
}

List<_AlbumItem> _sortedAlbums(
  List<_AlbumItem> items,
  LibrarySort sort,
  String query,
) {
  final list =
      items.where((a) => _matches(query, '${a.title} ${a.artist}')).toList();
  switch (sort) {
    case LibrarySort.nameAsc:
      list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    case LibrarySort.nameDesc:
      list.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
    case LibrarySort.countDesc:
      list.sort((a, b) => b.tracks.length.compareTo(a.tracks.length));
    case LibrarySort.artistAsc:
    case LibrarySort.recommended:
      list.sort(
          (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
  }
  return list;
}

List<Track> _sortedTracks(
  List<Track> items,
  LibrarySort sort,
  String query,
) {
  final list = items
      .where((t) => _matches(query, '${t.title} ${t.artist} ${t.album}'))
      .toList();
  switch (sort) {
    case LibrarySort.nameAsc:
      list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    case LibrarySort.nameDesc:
      list.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
    case LibrarySort.countDesc:
      list.sort((a, b) => b.duration.compareTo(a.duration));
    case LibrarySort.artistAsc:
      list.sort(
          (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
    case LibrarySort.recommended:
      break;
  }
  return list;
}

List<LocalSong> _sortedLocal(
  List<LocalSong> items,
  LibrarySort sort,
  String query,
) {
  final list = items
      .where((s) => _matches(query, '${s.title} ${s.artist} ${s.album}'))
      .toList();
  switch (sort) {
    case LibrarySort.nameAsc:
      list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    case LibrarySort.nameDesc:
      list.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
    case LibrarySort.countDesc:
      list.sort((a, b) => b.durationMs.compareTo(a.durationMs));
    case LibrarySort.artistAsc:
      list.sort(
          (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
    case LibrarySort.recommended:
      break;
  }
  return list;
}

/// Picks a renderer for the active display mode. Every mode is lazy/builder
/// based so a multi-thousand-track library stays responsive.
Widget _libraryView({
  required LibraryViewMode mode,
  required int count,
  required Widget Function(BuildContext, int) grid,
  required Widget Function(BuildContext, int) list,
  required Widget Function(BuildContext, int) compact,
  required Widget Function(BuildContext, int) cards,
  Widget? header,
}) {
  switch (mode) {
    case LibraryViewMode.grid:
      return _GridWrap(header: header, itemCount: count, itemBuilder: grid);
    case LibraryViewMode.list:
      return _ListWrap(header: header, itemCount: count, itemBuilder: list);
    case LibraryViewMode.compact:
      return _ListWrap(header: header, itemCount: count, itemBuilder: compact);
    case LibraryViewMode.cards:
      return _CardWrap(header: header, itemCount: count, itemBuilder: cards);
  }
}

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  LibraryViewMode _view = LibraryViewMode.grid;
  LibrarySort _sort = LibrarySort.recommended;
  final TextEditingController _filter = TextEditingController();
  String _query = '';
  int _lastTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _lastTabIndex = _tabs.index;
    // Rebuild only when the selected tab actually changes, not on every
    // animation frame of the swipe.
    _tabs.addListener(() {
      if (_tabs.index != _lastTabIndex) {
        _lastTabIndex = _tabs.index;
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _filter.dispose();
    super.dispose();
  }

  List<_AlbumItem> _deriveAlbums(List<Track> tracks) {
    final map = <String, _AlbumItem>{};
    for (final t in tracks) {
      final key = '${t.artist}__${t.album}';
      final existing = map[key];
      if (existing == null) {
        map[key] = _AlbumItem(
          title: t.album,
          artist: t.artist,
          artUrl: t.albumArtUrl,
          tracks: [t],
        );
      } else {
        map[key] = _AlbumItem(
          title: existing.title,
          artist: existing.artist,
          artUrl: existing.artUrl,
          tracks: [...existing.tracks, t],
        );
      }
    }
    final list = map.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final playlistsAsync = ref.watch(playlistsProvider);
    final artistsAsync = ref.watch(artistsProvider);
    final tracksAsync = ref.watch(tracksProvider);
    final playlists = playlistsAsync.asData?.value ?? const <Playlist>[];
    final artists = artistsAsync.asData?.value ?? const <Artist>[];
    final tracks = tracksAsync.asData?.value ?? const <Track>[];
    final albums = _deriveAlbums(tracks);
    final trackById = <String, Track>{for (final t in tracks) t.id: t};

    Object? error;
    if (playlistsAsync is AsyncError) error ??= playlistsAsync.error;
    if (artistsAsync is AsyncError) error ??= artistsAsync.error;
    if (tracksAsync is AsyncError) error ??= tracksAsync.error;

    final short = isShortLandscape(context);
    const tabPrompts = [
      'ls ./playlists',
      'ls ./artists',
      'ls ./albums',
      'ls ./downloads',
      'ls /sdcard/Music',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            pagePadding(context),
            short ? 8 : 16,
            pagePadding(context),
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('user@aesthetic ~ \$ library',
                  style: AppTypography.prompt(color: colors.green)),
              if (!short) ...[
                const SizedBox(height: 4),
                Text(tabPrompts[_tabs.index], style: AppTypography.caption()),
                const SizedBox(height: 10),
                _SummaryStrip(
                  playlists: playlists.length,
                  artists: artists.length,
                  albums: albums.length,
                  tracks: tracks.length,
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(child: _TabBar(controller: _tabs)),
                  const SizedBox(width: 8),
                  _ViewToggle(
                    mode: _view,
                    onChanged: (v) => setState(() => _view = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _FilterField(
                      controller: _filter,
                      query: _query,
                      label: 'filter ${tabPrompts[_tabs.index]}',
                      onChanged: (value) => setState(() => _query = value),
                      onClear: () {
                        _filter.clear();
                        setState(() => _query = '');
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  _SortMenu(
                    sort: _sort,
                    onChanged: (value) => setState(() => _sort = value),
                  ),
                ],
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                _ErrorBanner(
                  message: '$error',
                  onRetry: () {
                    ref.invalidate(playlistsProvider);
                    ref.invalidate(artistsProvider);
                    ref.invalidate(tracksProvider);
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _PlaylistsTab(
                playlists: _sortedPlaylists(playlists, _sort, _query),
                view: _view,
                trackById: trackById,
                loading: playlistsAsync.isLoading && playlists.isEmpty,
              ),
              _ArtistsTab(
                artists: _sortedArtists(artists, _sort, _query),
                albums: albums,
                view: _view,
                loading: artistsAsync.isLoading && artists.isEmpty,
              ),
              _AlbumsTab(
                albums: _sortedAlbums(albums, _sort, _query),
                view: _view,
                loading: tracksAsync.isLoading && albums.isEmpty,
              ),
              _DownloadsTab(view: _view, sort: _sort, query: _query),
              _LocalTab(view: _view, sort: _sort, query: _query),
            ],
          ),
        ),
      ],
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.controller});
  final TabController controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const labels = [
      'Lists',
      'Artists',
      'Albums',
      'Saved',
      'Device',
    ];
    return PixelCard(
      padding: const EdgeInsets.all(4),
      radius: 12,
      shadowOffset: const Offset(3, 3),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => controller.animateTo(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutBack,
                  padding:
                      const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  decoration: BoxDecoration(
                    color: controller.index == i
                        ? colors.cardElevated
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: controller.index == i
                          ? colors.accent
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      labels[i],
                      style: AppTypography.label(
                        color: controller.index == i
                            ? colors.accent
                            : colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.mode, required this.onChanged});
  final LibraryViewMode mode;
  final ValueChanged<LibraryViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final option in LibraryViewMode.values) ...[
          if (option != LibraryViewMode.grid) const SizedBox(width: 5),
          PixelButton.icon(
            icon: option.icon,
            size: 36,
            iconSize: 17,
            selected: mode == option,
            iconColor: mode == option ? colors.accent : colors.textSecondary,
            borderColor: mode == option ? colors.accent : colors.border,
            onTap: () => onChanged(option),
            tooltip: option.label,
          ),
        ],
      ],
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({
    required this.playlists,
    required this.artists,
    required this.albums,
    required this.tracks,
  });

  final int playlists;
  final int artists;
  final int albums;
  final int tracks;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      padding: const EdgeInsets.all(8),
      radius: 12,
      shadowOffset: const Offset(3, 3),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _StatChip(
            icon: PhosphorIconsBold.playlist,
            label: '$playlists lists',
            color: colors.cyan,
          ),
          _StatChip(
            icon: PhosphorIconsBold.usersThree,
            label: '$artists artists',
            color: colors.purple,
          ),
          _StatChip(
            icon: PhosphorIconsBold.vinylRecord,
            label: '$albums albums',
            color: colors.yellow,
          ),
          _StatChip(
            icon: PhosphorIconsBold.musicNotesSimple,
            label: '$tracks tracks',
            color: colors.green,
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: colors.cardElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(label, style: AppTypography.caption(color: colors.textPrimary)),
        ],
      ),
    );
  }
}

class _FilterField extends StatelessWidget {
  const _FilterField({
    required this.controller,
    required this.query,
    required this.label,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String query;
  final String label;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: colors.border, width: 2),
    );
    return SizedBox(
      height: 40,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: AppTypography.body(color: colors.textPrimary),
        decoration: InputDecoration(
          hintText: label,
          hintStyle: AppTypography.caption(),
          filled: true,
          fillColor: colors.card,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 8, right: 4),
            child: Icon(PhosphorIconsBold.magnifyingGlass,
                size: 15, color: colors.textSecondary),
          ),
          suffixIcon: query.isEmpty
              ? null
              : IconButton(
                  icon:
                      Icon(Icons.clear, size: 15, color: colors.textSecondary),
                  onPressed: onClear,
                  tooltip: 'Clear filter',
                ),
          border: outline,
          enabledBorder: outline,
          focusedBorder: outline.copyWith(
            borderSide: BorderSide(color: colors.accent, width: 2),
          ),
        ),
      ),
    );
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.sort, required this.onChanged});
  final LibrarySort sort;
  final ValueChanged<LibrarySort> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PopupMenuButton<LibrarySort>(
      initialValue: sort,
      color: colors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.border, width: 2),
      ),
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final option in LibrarySort.values)
          PopupMenuItem<LibrarySort>(
            value: option,
            child: Text(
              option.label,
              style: AppTypography.caption(color: colors.textPrimary),
            ),
          ),
      ],
      child: PixelButton.icon(
        icon: PhosphorIconsBold.sortAscending,
        size: 40,
        iconSize: 18,
        iconColor: colors.accent,
        borderColor: colors.accent,
        tooltip: 'Sort: ${sort.label}',
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      radius: 10,
      shadowOffset: const Offset(3, 3),
      padding: const EdgeInsets.all(10),
      borderColor: colors.red,
      child: Row(
        children: [
          Icon(PhosphorIconsBold.warning, size: 18, color: colors.red),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Could not refresh: $message',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.caption(color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 8),
          PixelButton.label(
            label: 'RETRY',
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            borderColor: colors.red,
            textColor: colors.red,
            onTap: onRetry,
          ),
        ],
      ),
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _gridColumns(context),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.78,
      ),
      itemCount: 6,
      itemBuilder: (context, index) => PixelCard(
        radius: 12,
        shadowOffset: const Offset(4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: Container(color: colors.cardElevated)),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Container(
                height: 10,
                decoration: BoxDecoration(
                  color: colors.cardElevated,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: PixelCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34, color: colors.textSecondary),
            const SizedBox(height: 10),
            Text(title, style: AppTypography.title(color: colors.textPrimary)),
            const SizedBox(height: 6),
            Text(message,
                style: AppTypography.caption(), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class _PlaylistsTab extends StatelessWidget {
  const _PlaylistsTab({
    required this.playlists,
    required this.view,
    required this.trackById,
    required this.loading,
  });

  final List<Playlist> playlists;
  final LibraryViewMode view;
  final Map<String, Track> trackById;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (loading && playlists.isEmpty) return const _LoadingView();
    if (playlists.isEmpty) {
      return const _EmptyState(
        icon: PhosphorIconsBold.playlist,
        title: 'No lists found',
        message: 'Nothing matches this filter. Try another search or sort.',
      );
    }

    final totalTracks =
        playlists.fold<int>(0, (sum, p) => sum + p.trackIds.length);
    final featured = playlists.first;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(PhosphorIconsFill.playlist, color: colors.cyan, size: 16),
            const SizedBox(width: 6),
            Text('${playlists.length} lists · $totalTracks tracks',
                style: AppTypography.caption(color: colors.cyan)),
          ],
        ),
        const SizedBox(height: 8),
        _PlaylistSpotlight(
          playlist: featured,
          samples: _playlistSamples(featured, trackById),
          onTap: () => context.push('/playlist/${featured.id}'),
        ),
      ],
    );

    return _libraryView(
      mode: view,
      header: header,
      count: playlists.length,
      grid: (context, i) => _PlaylistGridItem(
        playlist: playlists[i],
        samples: _playlistSamples(playlists[i], trackById),
        onTap: () => context.push('/playlist/${playlists[i].id}'),
      ).animate().fadeIn(delay: (18 * i).ms, duration: 160.ms),
      list: (context, i) => _PlaylistListItem(
        playlist: playlists[i],
        samples: _playlistSamples(playlists[i], trackById),
        onTap: () => context.push('/playlist/${playlists[i].id}'),
      ).animate().fadeIn(delay: (16 * i).ms, duration: 150.ms),
      compact: (context, i) => _CompactRow(
        title: playlists[i].title,
        subtitle: 'by ${playlists[i].owner}',
        trailing: '${playlists[i].trackIds.length} tracks',
        icon: PhosphorIconsRegular.playlist,
        color: colors.cyan,
        onTap: () => context.push('/playlist/${playlists[i].id}'),
      ),
      cards: (context, i) => _PlaylistCardItem(
        playlist: playlists[i],
        samples: _playlistSamples(playlists[i], trackById),
        onTap: () => context.push('/playlist/${playlists[i].id}'),
      ).animate().fadeIn(delay: (18 * i).ms, duration: 160.ms),
    );
  }
}

class _ArtistsTab extends StatelessWidget {
  const _ArtistsTab({
    required this.artists,
    required this.albums,
    required this.view,
    required this.loading,
  });

  final List<Artist> artists;
  final List<_AlbumItem> albums;
  final LibraryViewMode view;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (loading && artists.isEmpty) return const _LoadingView();
    if (artists.isEmpty) {
      return const _EmptyState(
        icon: PhosphorIconsBold.usersThree,
        title: 'No artists found',
        message: 'Add music to the library or clear the filter to see artists.',
      );
    }

    final infos = <String, _ArtistInfo>{
      for (final a in artists) a.id: _artistInfo(a.name, albums),
    };
    final featured = artists.first;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(PhosphorIconsFill.usersThree, color: colors.purple, size: 16),
            const SizedBox(width: 6),
            Text('${artists.length} artists in this library',
                style: AppTypography.caption(color: colors.purple)),
          ],
        ),
        const SizedBox(height: 8),
        _ArtistSpotlight(
          artist: featured,
          info: infos[featured.id] ??
              const _ArtistInfo(albums: 0, tracks: 0, topAlbums: []),
          onTap: () => context.push('/artist/${featured.id}'),
        ),
      ],
    );

    return _libraryView(
      mode: view,
      header: header,
      count: artists.length,
      grid: (context, i) => _ArtistGridItem(
        artist: artists[i],
        info: infos[artists[i].id] ??
            const _ArtistInfo(albums: 0, tracks: 0, topAlbums: []),
        onTap: () => context.push('/artist/${artists[i].id}'),
      ).animate().fadeIn(delay: (18 * i).ms, duration: 160.ms),
      list: (context, i) => _ArtistListItem(
        artist: artists[i],
        info: infos[artists[i].id] ??
            const _ArtistInfo(albums: 0, tracks: 0, topAlbums: []),
        onTap: () => context.push('/artist/${artists[i].id}'),
      ).animate().fadeIn(delay: (16 * i).ms, duration: 150.ms),
      compact: (context, i) {
        final info = infos[artists[i].id];
        return _CompactRow(
          title: artists[i].name,
          subtitle: '${info?.albums ?? 0} albums · ${info?.tracks ?? 0} tracks',
          trailing: _compactCount(artists[i].monthlyListeners),
          icon: PhosphorIconsRegular.usersThree,
          color: colors.purple,
          onTap: () => context.push('/artist/${artists[i].id}'),
        );
      },
      cards: (context, i) => _ArtistCardItem(
        artist: artists[i],
        info: infos[artists[i].id] ??
            const _ArtistInfo(albums: 0, tracks: 0, topAlbums: []),
        onTap: () => context.push('/artist/${artists[i].id}'),
      ).animate().fadeIn(delay: (18 * i).ms, duration: 160.ms),
    );
  }
}

class _AlbumsTab extends StatelessWidget {
  const _AlbumsTab({
    required this.albums,
    required this.view,
    required this.loading,
  });

  final List<_AlbumItem> albums;
  final LibraryViewMode view;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (loading && albums.isEmpty) return const _LoadingView();
    if (albums.isEmpty) {
      return const _EmptyState(
        icon: PhosphorIconsBold.vinylRecord,
        title: 'No albums found',
        message: 'Sync the library on your PC or clear the current filter.',
      );
    }

    void open(_AlbumItem a) => context.push('/album', extra: {
          'title': a.title,
          'artist': a.artist,
          'artUrl': a.artUrl,
        });

    final header = Row(
      children: [
        Icon(PhosphorIconsFill.vinylRecord, color: colors.yellow, size: 16),
        const SizedBox(width: 6),
        Text('${albums.length} albums',
            style: AppTypography.caption(color: colors.yellow)),
      ],
    );

    return _libraryView(
      mode: view,
      header: header,
      count: albums.length,
      grid: (context, i) => _AlbumGridItem(
        album: albums[i],
        onTap: () => open(albums[i]),
      ).animate().fadeIn(delay: (14 * i).ms, duration: 150.ms),
      list: (context, i) => _AlbumListItem(
        album: albums[i],
        onTap: () => open(albums[i]),
      ).animate().fadeIn(delay: (12 * i).ms, duration: 140.ms),
      compact: (context, i) => _CompactRow(
        title: albums[i].title,
        subtitle: albums[i].artist,
        trailing: '${albums[i].tracks.length} tracks',
        icon: PhosphorIconsRegular.vinylRecord,
        color: colors.yellow,
        onTap: () => open(albums[i]),
      ),
      cards: (context, i) => _AlbumCardItem(
        album: albums[i],
        onTap: () => open(albums[i]),
      ).animate().fadeIn(delay: (16 * i).ms, duration: 150.ms),
    );
  }
}

class _DownloadsTab extends ConsumerWidget {
  const _DownloadsTab({
    required this.view,
    required this.sort,
    required this.query,
  });

  final LibraryViewMode view;
  final LibrarySort sort;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(audioPlayerServiceProvider);
    final colors = context.colors;
    final downloadsAsync = ref.watch(downloadsProvider);
    final downloads = downloadsAsync.asData?.value ?? const <DownloadedTrack>[];
    final allTracks = downloads
        .map(
          (d) => Track(
            id: d.trackId.toString(),
            title: d.title,
            artist: d.artist,
            artistId: d.artist,
            album: d.album,
            albumArtUrl: d.artUrl,
            duration: d.duration,
            ext: d.ext,
          ),
        )
        .toList();
    final tracks = _sortedTracks(allTracks, sort, query);

    if (downloadsAsync.isLoading && downloads.isEmpty) {
      return const _LoadingView();
    }
    if (downloads.isEmpty) {
      return const _EmptyState(
        icon: PhosphorIconsFill.downloadSimple,
        title: 'Nothing saved yet',
        message: 'Tap download on a song to keep it available offline.',
      );
    }
    if (tracks.isEmpty) {
      return const _EmptyState(
        icon: PhosphorIconsBold.magnifyingGlass,
        title: 'No saved matches',
        message: 'Try a different filter or sort order.',
      );
    }

    final header = Row(
      children: [
        Icon(PhosphorIconsFill.downloadSimple, color: colors.green, size: 16),
        const SizedBox(width: 6),
        Text('${tracks.length} tracks available offline',
            style: AppTypography.caption(color: colors.green)),
      ],
    );

    return _libraryView(
      mode: view,
      header: header,
      count: tracks.length,
      grid: (context, i) => _TrackGridItem(
        track: tracks[i],
        badge: PhosphorIconsFill.checkCircle,
        onTap: () => audio.playTrack(tracks[i], queue: tracks, index: i),
      ).animate().fadeIn(delay: (18 * i).ms, duration: 150.ms),
      list: (context, i) => _TrackListItem(
        track: tracks[i],
        trailingIcon: PhosphorIconsFill.checkCircle,
        trailingColor: colors.green,
        onTap: () => audio.playTrack(tracks[i], queue: tracks, index: i),
      ).animate().fadeIn(delay: (14 * i).ms, duration: 140.ms),
      compact: (context, i) => _CompactRow(
        title: tracks[i].title,
        subtitle: tracks[i].artist,
        trailing: _fmt(tracks[i].duration),
        icon: PhosphorIconsFill.checkCircle,
        color: colors.green,
        onTap: () => audio.playTrack(tracks[i], queue: tracks, index: i),
      ),
      cards: (context, i) => _TrackCardItem(
        track: tracks[i],
        badge: PhosphorIconsFill.checkCircle,
        onTap: () => audio.playTrack(tracks[i], queue: tracks, index: i),
      ).animate().fadeIn(delay: (16 * i).ms, duration: 150.ms),
    );
  }
}

/// Music already downloaded on the phone. Works with no server connection.
class _LocalTab extends ConsumerWidget {
  const _LocalTab({
    required this.view,
    required this.sort,
    required this.query,
  });

  final LibraryViewMode view;
  final LibrarySort sort;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final audio = ref.watch(audioPlayerServiceProvider);
    final library = ref.watch(localSongsProvider);

    return library.when(
      loading: () => const _LoadingView(),
      error: (error, _) => Center(
        child: PixelCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PhosphorIconsBold.warning, size: 32, color: colors.red),
              const SizedBox(height: 10),
              Text('Could not read device music',
                  style: AppTypography.body(color: colors.textPrimary)),
              const SizedBox(height: 4),
              Text('$error',
                  style: AppTypography.caption(), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              PixelButton.label(
                label: 'TRY AGAIN',
                onTap: () => ref.invalidate(localSongsProvider),
              ),
            ],
          ),
        ),
      ),
      data: (songs) {
        if (songs.isEmpty) {
          return Center(
            child: PixelCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PhosphorIconsBold.musicNotesSimple,
                      size: 34, color: colors.textSecondary),
                  const SizedBox(height: 10),
                  Text(
                    'No songs found on this device.\n'
                    'Allow music access, then add some audio files.',
                    style: AppTypography.caption(),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  PixelButton.label(
                    label: 'GRANT ACCESS',
                    onTap: () async {
                      await ref
                          .read(localMusicServiceProvider)
                          .ensurePermission();
                      if (context.mounted) ref.invalidate(localSongsProvider);
                    },
                  ),
                ],
              ),
            ),
          );
        }

        final filtered = _sortedLocal(songs, sort, query);
        if (filtered.isEmpty) {
          return const _EmptyState(
            icon: PhosphorIconsBold.magnifyingGlass,
            title: 'No device matches',
            message: 'Try a different filter or sort order.',
          );
        }
        final tracks = filtered.map((s) => s.toTrack()).toList(growable: false);
        final header = Row(
          children: [
            Icon(PhosphorIconsBold.musicNotesSimple,
                color: colors.cyan, size: 16),
            const SizedBox(width: 6),
            Text(
              query.isEmpty
                  ? '${songs.length} songs on this device'
                  : '${filtered.length} of ${songs.length} songs',
              style: AppTypography.caption(color: colors.cyan),
            ),
          ],
        );

        return _libraryView(
          mode: view,
          header: header,
          count: filtered.length,
          grid: (context, i) => _LocalGridItem(
            song: filtered[i],
            onTap: () => audio.playTrack(tracks[i], queue: tracks, index: i),
          ),
          list: (context, i) => _LocalListItem(
            song: filtered[i],
            onTap: () => audio.playTrack(tracks[i], queue: tracks, index: i),
          ),
          compact: (context, i) => _CompactRow(
            title: filtered[i].title,
            subtitle: filtered[i].artist,
            trailing: _fmt(tracks[i].duration),
            icon: PhosphorIconsRegular.musicNotes,
            color: colors.cyan,
            onTap: () => audio.playTrack(tracks[i], queue: tracks, index: i),
          ),
          cards: (context, i) => _LocalCardItem(
            song: filtered[i],
            onTap: () => audio.playTrack(tracks[i], queue: tracks, index: i),
          ),
        );
      },
    );
  }
}

class _LocalGridItem extends ConsumerWidget {
  const _LocalGridItem({required this.song, required this.onTap});
  final LocalSong song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = ref.watch(localArtworkProvider(song.mediaId)).value;
    return _TrackGridItem(
      track: song.toTrack(),
      artUri: art,
      onTap: onTap,
    );
  }
}

class _LocalListItem extends ConsumerWidget {
  const _LocalListItem({required this.song, required this.onTap});
  final LocalSong song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = ref.watch(localArtworkProvider(song.mediaId)).value;
    return _TrackListItem(
      track: song.toTrack(),
      artUri: art,
      onTap: onTap,
    );
  }
}

int _gridColumns(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  if (w >= 900) return 5;
  if (w >= 600) return 4;
  if (w >= 380) return 3;
  return 2;
}

class _GridWrap extends StatelessWidget {
  const _GridWrap({
    required this.itemCount,
    required this.itemBuilder,
    this.header,
  });

  final int itemCount;
  final Widget Function(BuildContext, int) itemBuilder;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        if (header != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverToBoxAdapter(child: header),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _gridColumns(context),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 0.78,
            ),
            itemCount: itemCount,
            itemBuilder: itemBuilder,
          ),
        ),
      ],
    );
  }
}

class _ListWrap extends StatelessWidget {
  const _ListWrap({
    required this.itemCount,
    required this.itemBuilder,
    this.header,
  });

  final int itemCount;
  final Widget Function(BuildContext, int) itemBuilder;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: itemCount + (header == null ? 0 : 1),
      itemBuilder: (context, index) {
        if (header != null && index == 0) return header!;
        return itemBuilder(context, header == null ? index : index - 1);
      },
    );
  }
}

class _CardWrap extends StatelessWidget {
  const _CardWrap({
    required this.itemCount,
    required this.itemBuilder,
    this.header,
  });

  final int itemCount;
  final Widget Function(BuildContext, int) itemBuilder;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        if (header != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverToBoxAdapter(child: header),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          sliver: SliverList.builder(
            itemCount: itemCount,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: itemBuilder(context, i),
            ),
          ),
        ),
      ],
    );
  }
}

// --- Featured, compact and card layouts ---

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: colors.cardElevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.7), width: 2),
      ),
      child: Text(text,
          style: AppTypography.caption(color: color),
          overflow: TextOverflow.ellipsis),
    );
  }
}

class _PlaylistSpotlight extends StatelessWidget {
  const _PlaylistSpotlight({
    required this.playlist,
    required this.samples,
    required this.onTap,
  });

  final Playlist playlist;
  final List<String> samples;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final short = isShortLandscape(context);
    final artSize = short ? 62.0 : 82.0;
    return PixelCard(
      onTap: onTap,
      radius: 14,
      shadowOffset: const Offset(4, 4),
      padding: const EdgeInsets.all(10),
      borderColor: colors.cyan.withValues(alpha: 0.7),
      child: Row(
        children: [
          SizedBox(
            width: artSize,
            height: artSize,
            child: _Art(
              imageUrl: playlist.coverUrl,
              radiusTop: 8,
              label: playlist.title,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('FEATURED LIST',
                    style: AppTypography.label(color: colors.cyan)),
                const SizedBox(height: 4),
                Text(playlist.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.title(color: colors.textPrimary)),
                if (!short && playlist.description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(playlist.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption()),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _Pill(
                        text: '${playlist.trackIds.length} tracks',
                        color: colors.cyan),
                    _Pill(text: playlist.owner, color: colors.purple),
                    if (samples.isNotEmpty)
                      _Pill(
                          text: samples.take(2).join(' · '),
                          color: colors.green),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(PhosphorIconsBold.caretRight, color: colors.accent, size: 18),
        ],
      ),
    );
  }
}

class _ArtistSpotlight extends StatelessWidget {
  const _ArtistSpotlight({
    required this.artist,
    required this.info,
    required this.onTap,
  });

  final Artist artist;
  final _ArtistInfo info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final short = isShortLandscape(context);
    final size = short ? 58.0 : 78.0;
    return PixelCard(
      onTap: onTap,
      radius: 14,
      shadowOffset: const Offset(4, 4),
      padding: const EdgeInsets.all(10),
      borderColor: colors.purple.withValues(alpha: 0.7),
      child: Row(
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.purple, width: 3),
            ),
            clipBehavior: Clip.antiAlias,
            child: ArtworkImage(
              label: artist.name,
              url: artist.imageUrl,
              size: size,
              circle: true,
              cacheWidth: 200,
              icon: PhosphorIconsRegular.user,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('ARTIST SPOTLIGHT',
                    style: AppTypography.label(color: colors.purple)),
                const SizedBox(height: 4),
                Text(artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.title(color: colors.textPrimary)),
                if (!short)
                  Text(
                    artist.bio.isEmpty
                        ? 'Artist from your local Music Lab library.'
                        : artist.bio,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption(),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _Pill(
                        text: '${_compactCount(artist.monthlyListeners)} / mo',
                        color: colors.purple),
                    _Pill(text: '${info.albums} albums', color: colors.yellow),
                    _Pill(text: '${info.tracks} tracks', color: colors.green),
                    if (!short && info.topAlbums.isNotEmpty)
                      _Pill(text: info.topAlbums.first, color: colors.cyan),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(PhosphorIconsBold.caretRight, color: colors.accent, size: 18),
        ],
      ),
    );
  }
}

class _CompactRow extends StatelessWidget {
  const _CompactRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String trailing;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: PixelCard(
        onTap: onTap,
        radius: 9,
        shadowOffset: const Offset(3, 3),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: colors.cardElevated,
                borderRadius: BorderRadius.circular(7),
                border:
                    Border.all(color: color.withValues(alpha: 0.7), width: 2),
              ),
              child: Icon(icon, size: 15, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(color: colors.textPrimary)),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption()),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(trailing, style: AppTypography.caption(color: color)),
          ],
        ),
      ),
    );
  }
}

class _PlaylistCardItem extends StatelessWidget {
  const _PlaylistCardItem({
    required this.playlist,
    required this.samples,
    required this.onTap,
  });

  final Playlist playlist;
  final List<String> samples;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      onTap: onTap,
      radius: 12,
      shadowOffset: const Offset(4, 4),
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            height: 88,
            child: _Art(
              imageUrl: playlist.coverUrl,
              radiusTop: 8,
              label: playlist.title,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(playlist.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.title(color: colors.textPrimary)),
                const SizedBox(height: 4),
                Text(
                  playlist.description.isEmpty
                      ? 'A playlist from your library.'
                      : playlist.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption(),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _Pill(
                        text: '${playlist.trackIds.length} tracks',
                        color: colors.cyan),
                    _Pill(text: playlist.owner, color: colors.purple),
                  ],
                ),
                if (samples.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(samples.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            AppTypography.caption(color: colors.textSecondary)),
                  ),
              ],
            ),
          ),
          Icon(PhosphorIconsBold.caretRight, color: colors.accent, size: 18),
        ],
      ),
    );
  }
}

class _ArtistCardItem extends StatelessWidget {
  const _ArtistCardItem({
    required this.artist,
    required this.info,
    required this.onTap,
  });

  final Artist artist;
  final _ArtistInfo info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      onTap: onTap,
      radius: 12,
      shadowOffset: const Offset(4, 4),
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.purple, width: 3),
            ),
            clipBehavior: Clip.antiAlias,
            child: ArtworkImage(
              label: artist.name,
              url: artist.imageUrl,
              size: 88,
              circle: true,
              cacheWidth: 200,
              icon: PhosphorIconsRegular.user,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.title(color: colors.textPrimary)),
                const SizedBox(height: 4),
                Text(
                  artist.bio.isEmpty
                      ? 'Artist from your local Music Lab library.'
                      : artist.bio,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption(),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _Pill(
                        text: '${_compactCount(artist.monthlyListeners)} / mo',
                        color: colors.purple),
                    _Pill(text: '${info.albums} albums', color: colors.yellow),
                    _Pill(text: '${info.tracks} tracks', color: colors.green),
                    for (final genre in artist.genres.take(2))
                      _Pill(text: genre, color: colors.cyan),
                  ],
                ),
                if (info.topAlbums.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text('Top: ${info.topAlbums.join(' · ')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            AppTypography.caption(color: colors.textSecondary)),
                  ),
              ],
            ),
          ),
          Icon(PhosphorIconsBold.caretRight, color: colors.accent, size: 18),
        ],
      ),
    );
  }
}

class _AlbumCardItem extends StatelessWidget {
  const _AlbumCardItem({required this.album, required this.onTap});
  final _AlbumItem album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      onTap: onTap,
      radius: 12,
      shadowOffset: const Offset(4, 4),
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            height: 88,
            child: _Art(
              imageUrl: album.artUrl,
              radiusTop: 8,
              label: album.title,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.title(color: colors.textPrimary)),
                const SizedBox(height: 4),
                Text(album.artist, style: AppTypography.caption()),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    _Pill(
                        text: '${album.tracks.length} tracks',
                        color: colors.yellow),
                    if (album.tracks.isNotEmpty)
                      _Pill(
                          text: _fmt(album.tracks.first.duration),
                          color: colors.cyan),
                  ],
                ),
                if (album.tracks.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(album.tracks.first.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            AppTypography.caption(color: colors.textSecondary)),
                  ),
              ],
            ),
          ),
          Icon(PhosphorIconsRegular.vinylRecord,
              color: colors.textSecondary, size: 18),
        ],
      ),
    );
  }
}

class _TrackCardItem extends StatelessWidget {
  const _TrackCardItem({
    required this.track,
    required this.onTap,
    this.badge,
    this.artUri,
  });

  final Track track;
  final VoidCallback onTap;
  final IconData? badge;
  final Uri? artUri;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      onTap: onTap,
      radius: 12,
      shadowOffset: const Offset(4, 4),
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _Art(
                  imageUrl: track.albumArtUrl,
                  artUri: artUri,
                  radiusTop: 8,
                  label: '${track.title} ${track.artist}',
                ),
                if (badge != null)
                  Positioned(
                    right: 4,
                    top: 4,
                    child: Icon(badge, size: 16, color: colors.green),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.title(color: colors.textPrimary)),
                const SizedBox(height: 4),
                Text(track.artist, style: AppTypography.caption()),
                if (track.album.isNotEmpty)
                  Text(track.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          AppTypography.caption(color: colors.textSecondary)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(_fmt(track.duration),
              style: AppTypography.caption(color: colors.accent)),
        ],
      ),
    );
  }
}

class _LocalCardItem extends ConsumerWidget {
  const _LocalCardItem({required this.song, required this.onTap});
  final LocalSong song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = ref.watch(localArtworkProvider(song.mediaId)).value;
    return _TrackCardItem(
      track: song.toTrack(),
      artUri: art,
      onTap: onTap,
    );
  }
}

// --- Grid items ---

class _PlaylistGridItem extends StatelessWidget {
  const _PlaylistGridItem({
    required this.playlist,
    required this.samples,
    required this.onTap,
  });
  final Playlist playlist;
  final List<String> samples;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      onTap: onTap,
      radius: 12,
      shadowOffset: const Offset(4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _Art(
              imageUrl: playlist.coverUrl,
              radiusTop: 10,
              label: playlist.title,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(playlist.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label(color: colors.textPrimary)),
                const SizedBox(height: 2),
                Text('${playlist.trackIds.length} tracks · ${playlist.owner}',
                    style: AppTypography.caption()),
                if (samples.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    samples.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption(color: colors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistGridItem extends StatelessWidget {
  const _ArtistGridItem({
    required this.artist,
    required this.info,
    required this.onTap,
  });
  final Artist artist;
  final _ArtistInfo info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      onTap: onTap,
      radius: 12,
      shadowOffset: const Offset(4, 4),
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.purple, width: 3),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ArtworkImage(
                    label: artist.name,
                    url: artist.imageUrl,
                    circle: true,
                    cacheWidth: 400,
                    icon: PhosphorIconsRegular.user,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(artist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTypography.label(color: colors.textPrimary)),
          Text(
            '${_compactCount(artist.monthlyListeners)} · ${info.albums} albums',
            style: AppTypography.caption(),
          ),
        ],
      ),
    );
  }
}

class _AlbumGridItem extends StatelessWidget {
  const _AlbumGridItem({required this.album, required this.onTap});
  final _AlbumItem album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      onTap: onTap,
      radius: 12,
      shadowOffset: const Offset(4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _Art(
              imageUrl: album.artUrl,
              radiusTop: 10,
              label: album.title,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label(color: colors.textPrimary)),
                Text(album.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackGridItem extends StatelessWidget {
  const _TrackGridItem({
    required this.track,
    required this.onTap,
    this.badge,
    this.artUri,
  });
  final Track track;
  final VoidCallback onTap;
  final IconData? badge;
  final Uri? artUri;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PixelCard(
      onTap: onTap,
      radius: 12,
      shadowOffset: const Offset(4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _Art(
                  imageUrl: track.albumArtUrl,
                  artUri: artUri,
                  radiusTop: 10,
                  label: '${track.title} ${track.artist}',
                ),
                if (badge != null)
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Icon(badge, size: 18, color: colors.green),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label(color: colors.textPrimary)),
                Text(track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// --- List items ---

class _PlaylistListItem extends StatelessWidget {
  const _PlaylistListItem({
    required this.playlist,
    required this.samples,
    required this.onTap,
  });
  final Playlist playlist;
  final List<String> samples;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PixelCard(
        onTap: onTap,
        radius: 12,
        shadowOffset: const Offset(4, 4),
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            _Thumb(imageUrl: playlist.coverUrl, label: playlist.title),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(playlist.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(color: colors.textPrimary)),
                  Text('${playlist.trackIds.length} tracks · ${playlist.owner}',
                      style: AppTypography.caption()),
                  if (playlist.description.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(playlist.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption()),
                  ],
                  if (samples.isNotEmpty)
                    Text(samples.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            AppTypography.caption(color: colors.textSecondary)),
                ],
              ),
            ),
            Icon(PhosphorIconsRegular.playlist, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _ArtistListItem extends StatelessWidget {
  const _ArtistListItem({
    required this.artist,
    required this.info,
    required this.onTap,
  });
  final Artist artist;
  final _ArtistInfo info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PixelCard(
        onTap: onTap,
        radius: 12,
        shadowOffset: const Offset(4, 4),
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: colors.purple, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: ArtworkImage(
                label: artist.name,
                url: artist.imageUrl,
                size: 48,
                circle: true,
                cacheWidth: 140,
                icon: PhosphorIconsRegular.user,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(artist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(color: colors.textPrimary)),
                  Text(
                    '${_compactCount(artist.monthlyListeners)} listeners · '
                    '${info.albums} albums · ${info.tracks} tracks',
                    style: AppTypography.caption(),
                  ),
                  if (artist.genres.isNotEmpty)
                    Text(artist.genres.take(3).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption(color: colors.purple)),
                  if (info.topAlbums.isNotEmpty)
                    Text('Top: ${info.topAlbums.join(', ')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            AppTypography.caption(color: colors.textSecondary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlbumListItem extends StatelessWidget {
  const _AlbumListItem({required this.album, required this.onTap});
  final _AlbumItem album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PixelCard(
        onTap: onTap,
        radius: 12,
        shadowOffset: const Offset(4, 4),
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            _Thumb(imageUrl: album.artUrl, label: album.title),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(album.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(color: colors.textPrimary)),
                  Text('${album.artist} · ${album.tracks.length} tracks',
                      style: AppTypography.caption()),
                ],
              ),
            ),
            Icon(PhosphorIconsRegular.vinylRecord, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _TrackListItem extends StatelessWidget {
  const _TrackListItem({
    required this.track,
    required this.onTap,
    this.trailingIcon,
    this.trailingColor,
    this.artUri,
  });
  final Track track;
  final VoidCallback onTap;
  final IconData? trailingIcon;
  final Color? trailingColor;
  final Uri? artUri;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PixelCard(
        onTap: onTap,
        radius: 12,
        shadowOffset: const Offset(4, 4),
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            _Thumb(
              imageUrl: track.albumArtUrl,
              artUri: artUri,
              label: '${track.title} ${track.artist}',
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(color: colors.textPrimary)),
                  Text(track.artist, style: AppTypography.caption()),
                ],
              ),
            ),
            if (trailingIcon != null)
              Icon(trailingIcon,
                  color: trailingColor ?? colors.textSecondary, size: 18)
            else
              Text(_fmt(track.duration), style: AppTypography.caption()),
          ],
        ),
      ),
    );
  }
}

class _Art extends StatelessWidget {
  const _Art({
    required this.imageUrl,
    this.radiusTop = 0,
    this.artUri,
    this.label = '',
  });
  final String imageUrl;
  final double radiusTop;
  final Uri? artUri;
  final String label;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(radiusTop)),
      child: _albumArt(
        context,
        imageUrl: imageUrl,
        artUri: artUri,
        label: label,
        aspectRatio: 1,
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.imageUrl, this.artUri, this.label = ''});
  final String imageUrl;
  final Uri? artUri;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: _albumArt(
        context,
        imageUrl: imageUrl,
        artUri: artUri,
        label: label,
        cacheWidth: 140,
      ),
    );
  }
}

/// One artwork widget for both server covers and on-device embedded covers.
Widget _albumArt(
  BuildContext context, {
  required String imageUrl,
  Uri? artUri,
  String label = '',
  int cacheWidth = 240,
  double? aspectRatio,
}) {
  final local = artUri?.scheme == 'file' ? artUri!.toFilePath() : null;
  return ArtworkImage(
    label: label,
    url: imageUrl,
    localPath: local,
    cacheWidth: cacheWidth,
    aspectRatio: aspectRatio,
  );
}

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}
