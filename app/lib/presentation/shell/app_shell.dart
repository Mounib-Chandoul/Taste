import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/core.dart';
import '../../data/models/models.dart';
import '../providers/app_providers.dart';
import '../providers/session_actions.dart';
import '../widgets/mini_player.dart';
import '../screens/home/home_screen.dart';
import '../screens/search/search_screen.dart';
import '../screens/library/library_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/social/social_screen.dart';

class _NavItem {
  const _NavItem(this.icon, this.activeIcon, this.label);
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

const _navItems = <_NavItem>[
  _NavItem(PhosphorIconsRegular.house, PhosphorIconsFill.house, 'Home'),
  _NavItem(PhosphorIconsRegular.magnifyingGlass,
      PhosphorIconsFill.magnifyingGlass, 'Search'),
  _NavItem(
      PhosphorIconsRegular.playlist, PhosphorIconsFill.playlist, 'Library'),
  _NavItem(
      PhosphorIconsRegular.chatCircle, PhosphorIconsFill.chatCircle, 'Social'),
  _NavItem(PhosphorIconsRegular.gearSix, PhosphorIconsFill.gearSix, 'Settings'),
];

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final PageController _pageController;
  Timer? _syncTimer;
  Timer? _autoStartTimer;
  Timer? _socialTimer;
  final Map<int, int> _lastUnread = {};

  @override
  void initState() {
    super.initState();
    final initial = ref.read(shellTabProvider);
    _pageController = PageController(initialPage: initial);
    // Restore the last tab after preferences are ready; this keeps returning
    // to the app exactly where the user left it.
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted || !prefs.containsKey('shell.tab')) return;
      final saved = prefs.getInt('shell.tab') ?? 0;
      if (saved < 0 || saved >= _navItems.length || saved == initial) return;
      ref.read(shellTabProvider.notifier).state = saved;
      _pageController.jumpToPage(saved);
    });
    // Keeps the restored sleep deadline alive and counting for this session.
    ref.listen(sleepTimerControllerProvider, (_, __) {});
    // Start throttled queue/position syncing for signed-in sessions.
    ref.read(playbackSyncProvider);
    // If Android notifications were denied at startup, ask again the first
    // time music actually plays so the shade controls can appear.
    ref.read(notificationPermissionNudgeProvider);

    // Cheap ETag revalidation keeps newly added songs visible without a
    // manual rescan/restart. A 304 costs one small request and no JSON parse.
    _autoStartTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_syncAndAutoDownload());
    });
    _syncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(_syncAndAutoDownload());
    });
    // A light global poll keeps the Social badge current even on other tabs;
    // the open chat still uses its faster 4-second poll. New messages raise a
    // short in-app toast (true OS push needs a push provider and is documented
    // as a deliberate no-cloud limitation).
    ref.listen(roomsProvider, (_, next) {
      final rooms = next.asData?.value ?? const <ChatRoom>[];
      // Riverpod exposes AsyncLoading while an invalidate is in flight, so the
      // previous AsyncValue is not a reliable baseline. Keep our own map.
      for (final room in rooms) {
        final before = _lastUnread[room.id];
        if (before != null && room.unread > before) {
          final path =
              GoRouter.of(context).routerDelegate.currentConfiguration.uri.path;
          if (path != '/chat/${room.id}') {
            _notifyNewMessage(room);
          }
        }
      }
      _lastUnread
        ..clear()
        ..addEntries(rooms.map((r) => MapEntry(r.id, r.unread)));
    });
    _socialTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || ref.read(backendSessionProvider) == null) return;
      ref.invalidate(roomsProvider);
    });
  }

  void _notifyNewMessage(ChatRoom room) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final title = room.isDm ? room.displayName : '#${room.displayName}';
    final preview = room.lastMessage.isEmpty ? 'new message' : room.lastMessage;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('$title: $preview', maxLines: 2),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'OPEN',
          onPressed: () => context.push('/chat/${room.id}'),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _autoStartTimer?.cancel();
    _socialTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _syncAndAutoDownload() async {
    await syncLibrary(ref);
    final service = ref.read(autoDownloadServiceProvider);
    if (service != null) await service.run();
  }

  void _goTo(int index) {
    // Tapping the nav while typing should close the keyboard, not leave it
    // hovering over the next tab.
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(shellTabProvider.notifier).state = index;
    unawaited(SharedPreferences.getInstance()
        .then((p) => p.setInt('shell.tab', index)));
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 240),
      curve: Curves.ease,
    );
  }

  void _onPageChanged(int index) {
    // Swiping away from Search should dismiss its keyboard too.
    FocusManager.instance.primaryFocus?.unfocus();
    if (ref.read(shellTabProvider) != index) {
      ref.read(shellTabProvider.notifier).state = index;
    }
    unawaited(SharedPreferences.getInstance()
        .then((p) => p.setInt('shell.tab', index)));
  }

  void _openNowPlaying() {
    FocusManager.instance.primaryFocus?.unfocus();
    context.push('/now-playing');
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(shellTabProvider);
    final unread = ref.watch(socialUnreadProvider);
    final colors = context.colors;
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= Breakpoints.rail;

    final pages = <Widget>[
      const KeyedSubtree(
          key: PageStorageKey('shell-home'), child: HomeScreen()),
      const KeyedSubtree(
          key: PageStorageKey('shell-search'), child: SearchScreen()),
      const KeyedSubtree(
          key: PageStorageKey('shell-library'), child: LibraryScreen()),
      const KeyedSubtree(
          key: PageStorageKey('shell-social'), child: SocialScreen()),
      const KeyedSubtree(
          key: PageStorageKey('shell-settings'), child: SettingsScreen()),
    ];

    final pageView = PageView(
      controller: _pageController,
      onPageChanged: _onPageChanged,
      physics: const BouncingScrollPhysics(),
      children: pages,
    );

    final mini = MiniPlayer(onExpand: _openNowPlaying);

    if (useRail) {
      return Scaffold(
        backgroundColor: colors.background,
        body: GridBackground(
          child: SafeArea(
            child: Row(
              children: [
                _LeftRail(
                  index: index,
                  unread: unread,
                  onSelect: _goTo,
                ),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: pageView),
                      mini,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.background,
      body: GridBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(child: pageView),
              mini,
              _BottomNav(index: index, onSelect: _goTo),
            ],
          ),
        ),
      ),
    );
  }
}

class _LeftRail extends StatelessWidget {
  const _LeftRail({
    required this.index,
    required this.unread,
    required this.onSelect,
  });
  final int index;
  final int unread;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final compact = isShortLandscape(context);
    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(6, 6, 4, 6)
          : const EdgeInsets.fromLTRB(10, 10, 6, 10),
      child: PixelCard(
        radius: 16,
        borderWidth: 2.5,
        shadowOffset: const Offset(5, 5),
        padding: compact
            ? const EdgeInsets.symmetric(vertical: 6, horizontal: 6)
            : const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        color: colors.card,
        child: SizedBox(
          width: compact ? 48 : 64,
          child: Column(
            children: [
              Container(
                width: compact ? 8 : 10,
                height: compact ? 8 : 10,
                decoration: BoxDecoration(
                  color: colors.green,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.border, width: 2),
                ),
              ),
              SizedBox(height: compact ? 8 : 16),
              for (var i = 0; i < _navItems.length; i++) ...[
                _RailButton(
                  item: _navItems[i],
                  selected: i == index,
                  dotColor: colors.accentCycle[i % colors.accentCycle.length],
                  unread: i == 3 ? unread : 0,
                  onTap: () => onSelect(i),
                  compact: compact,
                ),
                SizedBox(height: compact ? 4 : 10),
              ],
              const Spacer(),
              if (!compact)
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colors.cyan,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.item,
    required this.selected,
    required this.dotColor,
    required this.unread,
    required this.onTap,
    this.compact = false,
  });
  final _NavItem item;
  final bool selected;
  final Color dotColor;
  final int unread;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Badge.count(
          count: unread,
          backgroundColor: colors.accent,
          textStyle: AppTypography.label(color: colors.card),
          child: PixelButton.icon(
            icon: selected ? item.activeIcon : item.icon,
            onTap: onTap,
            size: compact ? 38 : 44,
            iconSize: compact ? 19 : 22,
            iconColor: selected ? colors.accent : colors.textSecondary,
            selected: selected,
            color: selected ? colors.cardElevated : colors.card,
            borderColor: selected ? colors.accent : colors.border,
            tooltip: item.label,
          ),
        ),
        SizedBox(height: compact ? 2 : 4),
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: compact ? 5 : 6,
          height: compact ? 5 : 6,
          decoration: BoxDecoration(
            color: selected ? dotColor : Colors.transparent,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? dotColor : colors.border,
              width: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.index,
    required this.onSelect,
  });
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: PixelCard(
          radius: 16,
          borderWidth: 2.5,
          shadowOffset: const Offset(4, 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          color: colors.card,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < _navItems.length; i++)
                _BottomNavItem(
                  item: _navItems[i],
                  selected: i == index,
                  dotColor: colors.accentCycle[i % colors.accentCycle.length],
                  onTap: () => onSelect(i),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.item,
    required this.selected,
    required this.dotColor,
    required this.onTap,
  });
  final _NavItem item;
  final bool selected;
  final Color dotColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? colors.cardElevated : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? colors.border : Colors.transparent,
            width: 2,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? item.activeIcon : item.icon,
              size: 22,
              color: selected ? colors.accent : colors.textSecondary,
            ),
            const SizedBox(height: 4),
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: selected ? dotColor : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
