import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import '../../../data/models/models.dart';
import '../../providers/app_providers.dart';
import 'social_widgets.dart';

/// A Discord-like channel/DM with polling instead of WebSockets: cheap on the
/// home server, works over Tailscale Funnel, and needs no extra port.
class ChatRoomScreen extends ConsumerStatefulWidget {
  const ChatRoomScreen({super.key, required this.roomId});

  final int roomId;

  @override
  ConsumerState<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends ConsumerState<ChatRoomScreen>
    with WidgetsBindingObserver {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  final _scroll = ScrollController();
  final _searchCtrl = TextEditingController();
  Timer? _poll;
  Timer? _typingThrottle;
  bool _searching = false;
  Future<List<ChatMessage>>? _searchFuture;
  ChatMessage? _replyTo;
  bool _sending = false;
  int? _busyMessageId;
  String? _error;
  List<ChatMessage> _older = [];
  bool _loadingOlder = false;
  bool _hasOlder = true;
  // Track the last message ID, not the count: the server caps a room at 50
  // messages, so length stops changing once a room is busy.
  int? _lastMessageId;
  bool _atBottom = true;
  bool _hasNewer = false;
  final _receiptSent = <int>{};
  bool _sendingReceipts = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      final atBottom = pos.pixels >= pos.maxScrollExtent - 80;
      if (atBottom != _atBottom) {
        setState(() {
          _atBottom = atBottom;
          if (atBottom) _hasNewer = false;
        });
      }
    });
    // The message list arrives after the room DTO; receipts are sent as soon
    // as the first payload lands instead of racing an empty cached provider.
    ref.listen(messagesProvider(widget.roomId), (_, next) {
      final messages = next.asData?.value;
      if (messages != null) unawaited(_sendReceipts(messages));
    });
    _markRead();
    _startPolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _poll?.cancel();
      _poll = null;
    } else if (state == AppLifecycleState.resumed && mounted) {
      _startPolling();
    }
  }

  void _startPolling() {
    if (_poll != null) return;
    // Short polling gives a live feel without opening a second port or
    // requiring a persistent connection through the Funnel.
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      ref.invalidate(messagesProvider(widget.roomId));
      ref.invalidate(roomsProvider);
      _markRead();
    });
  }

  Future<void> _markRead() async {
    final api = ref.read(socialApiProvider);
    if (api == null) return;
    try {
      await api.markRead(widget.roomId);
    } catch (_) {
      // A failed read receipt must never become an uncaught zone error.
    }
    final messages = ref.read(messagesProvider(widget.roomId)).asData?.value ??
        const <ChatMessage>[];
    unawaited(_sendReceipts(messages));
  }

  /// Sends per-message read receipts oldest-first so the server's last_read
  /// marker ends at the newest visible message, not an arbitrary middle one.
  Future<void> _sendReceipts(List<ChatMessage> messages) async {
    final api = ref.read(socialApiProvider);
    if (api == null || _sendingReceipts) return;
    final meId = ref.read(backendSessionProvider)?.account.id ?? -1;
    final pending = messages
        .where((m) =>
            m.senderId != meId &&
            !m.readBy.contains(meId) &&
            !_receiptSent.contains(m.id))
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    if (pending.isEmpty) return;
    _sendingReceipts = true;
    try {
      for (final message in pending) {
        try {
          await api.markMessageRead(message.id);
          _receiptSent.add(message.id);
        } catch (_) {
          break; // retry on the next successful poll
        }
      }
    } finally {
      _sendingReceipts = false;
    }
  }

  void _onComposerChanged(String text) {
    final api = ref.read(socialApiProvider);
    if (api == null || text.trim().isEmpty || _typingThrottle != null) return;
    _typingThrottle = Timer(const Duration(seconds: 2), () {
      _typingThrottle = null;
      unawaited(api.sendTyping(widget.roomId).catchError((_) {}));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _typingThrottle?.cancel();
    _composer.dispose();
    _composerFocus.dispose();
    _searchCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The server returns the newest 50 messages. Page backwards on demand so
  /// old conversations stay reachable without loading everything at once.
  Future<void> _loadOlder(int beforeId) async {
    final api = ref.read(socialApiProvider);
    if (api == null || _loadingOlder || !_hasOlder || !mounted) return;
    setState(() => _loadingOlder = true);
    final previousOffset = _scroll.hasClients ? _scroll.offset : 0.0;
    try {
      final page = await api.messages(widget.roomId, before: beforeId);
      if (!mounted) return;
      if (page.isEmpty) {
        setState(() => _hasOlder = false);
        return;
      }
      setState(() {
        final known = _older.map((m) => m.id).toSet();
        known.addAll((ref.read(messagesProvider(widget.roomId)).asData?.value ??
                const <ChatMessage>[])
            .map((m) => m.id));
        final fresh = page.where((m) => !known.contains(m.id)).toList();
        _older = [...fresh, ..._older];
        if (page.length < 50 || fresh.isEmpty) _hasOlder = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(previousOffset + page.length * 84);
      });
    } catch (_) {
      if (mounted) setState(() => _hasOlder = false);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  void _maybeScroll(List<ChatMessage> messages) {
    if (messages.isEmpty) return;
    final lastId = messages.last.id;
    final changed = lastId != _lastMessageId;
    _lastMessageId = lastId;
    if (!changed) return;
    if (_atBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      });
    } else {
      // Respect the reader: keep their position and offer a jump button.
      _hasNewer = true;
    }
  }

  Future<void> _send() async {
    final api = ref.read(socialApiProvider);
    final text = _composer.text.trim();
    if (api == null || text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await api.sendMessage(widget.roomId, text, parentId: _replyTo?.id);
      if (!mounted) return;
      _composer.clear();
      _replyTo = null;
      _typingThrottle?.cancel();
      _typingThrottle = null;
      ref.invalidate(messagesProvider(widget.roomId));
      ref.invalidate(roomsProvider);
      setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _shareTrack() async {
    final api = ref.read(socialApiProvider);
    if (api == null || _sending) return;
    final session = ref.read(backendSessionProvider);
    if (session == null) {
      setState(() => _error = 'Connect to a server to share tracks.');
      return;
    }
    final tracks = ref.read(tracksProvider).asData?.value ?? const <Track>[];
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.card,
      builder: (_) => _TrackPicker(tracks: tracks),
    );
    if (picked == null) return;
    setState(() => _sending = true);
    try {
      await api.sendMessage(widget.roomId, '', trackId: picked);
      if (!mounted) return;
      ref.invalidate(messagesProvider(widget.roomId));
      ref.invalidate(roomsProvider);
      setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _react(ChatMessage message) async {
    final api = ref.read(socialApiProvider);
    if (api == null || _busyMessageId != null) return;
    final emoji = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.colors.card,
      builder: (_) => const _ReactionPicker(),
    );
    if (emoji == null || !mounted) return;
    setState(() => _busyMessageId = message.id);
    try {
      await api.react(message.id, emoji);
      if (mounted) {
        ref.invalidate(messagesProvider(widget.roomId));
        setState(() => _error = null);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busyMessageId = null);
    }
  }

  Future<void> _delete(ChatMessage message) async {
    final api = ref.read(socialApiProvider);
    if (api == null || _busyMessageId != null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.card,
        title: Text('Delete message?', style: AppTypography.title()),
        content: Text('It will be removed for everyone in this room.',
            style: AppTypography.body()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busyMessageId = message.id);
    try {
      await api.deleteMessage(message.id);
      if (!mounted) return;
      ref.invalidate(messagesProvider(widget.roomId));
      ref.invalidate(roomsProvider);
      setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busyMessageId = null);
    }
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _searchCtrl.clear();
        _searchFuture = null;
      }
    });
  }

  void _runSearch(String query) {
    final api = ref.read(socialApiProvider);
    if (api == null || query.trim().isEmpty) return;
    setState(() => _searchFuture = api.messages(widget.roomId, query: query));
  }

  Future<void> _shareRoom() async {
    final api = ref.read(socialApiProvider);
    if (api == null) return;
    final base = api.base.replaceAll(RegExp(r'/+$'), '');
    final appLink = Uri(
      scheme: 'musiclab',
      host: 'chat',
      queryParameters: {'s': base, 'r': '${widget.roomId}'},
    ).toString();
    // Flutter web uses hash routing, so the invite must live after the '#'.
    final query = Uri(queryParameters: {'s': base, 'r': '${widget.roomId}'});
    final webLink = '$base/player/#/$query';
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.colors.card,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('invite --channel=${widget.roomId}',
                  style: AppTypography.prompt(color: context.colors.cyan)),
              const SizedBox(height: 12),
              Text(
                'APP LINK (opens the Android app)',
                style: AppTypography.label(color: context.colors.textSecondary),
              ),
              const SizedBox(height: 6),
              Text(appLink, style: AppTypography.caption()),
              const SizedBox(height: 8),
              PixelButton.label(
                label: 'COPY APP LINK',
                onTap: () {
                  unawaited(Clipboard.setData(ClipboardData(text: appLink)));
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 16),
              Text(
                'WEB LINK (opens Music Lab in a browser)',
                style: AppTypography.label(color: context.colors.textSecondary),
              ),
              const SizedBox(height: 6),
              Text(webLink, style: AppTypography.caption()),
              const SizedBox(height: 8),
              PixelButton.label(
                label: 'COPY WEB LINK',
                onTap: () {
                  unawaited(Clipboard.setData(ClipboardData(text: webLink)));
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _leave() async {
    final api = ref.read(socialApiProvider);
    if (api == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.card,
        title: Text('Leave channel?', style: AppTypography.title()),
        content: Text('You will stop receiving messages here.',
            style: AppTypography.body()),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('CANCEL')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('LEAVE')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await api.leaveRoom(widget.roomId);
      if (!mounted) return;
      ref.invalidate(roomsProvider);
      context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _reply(ChatMessage message) async {
    if (!mounted) return;
    setState(() => _replyTo = message);
    FocusScope.of(context).requestFocus(_composerFocus);
  }

  Future<void> _play(SharedTrack track) async {
    final session = ref.read(backendSessionProvider);
    if (session == null) return;
    final all = ref.read(tracksProvider).asData?.value ?? const <Track>[];
    final target = session.repository.pixelTrackForRealId(track.id);
    if (target == null) {
      setState(() => _error = 'That track is not in your library yet.');
      return;
    }
    final index = all.indexWhere((t) => t.id == target.id);
    final queue = index >= 0 ? all : <Track>[target];
    await ref.read(audioPlayerServiceProvider).playTrack(
          target,
          queue: queue,
          index: index >= 0 ? index : 0,
        );
    if (mounted) context.push('/now-playing');
  }

  void _showMembers() {
    final rooms = ref.read(roomsProvider).asData?.value ?? const <ChatRoom>[];
    final canModerate =
        rooms.where((r) => r.id == widget.roomId).firstOrNull?.canModerate ??
            false;
    final meId = ref.read(backendSessionProvider)?.account.id ?? -1;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.card,
      builder: (_) => _MembersSheet(
        roomId: widget.roomId,
        canModerate: canModerate,
        meId: meId,
      ),
    );
  }

  Widget _searchResults(Color accent) {
    final future = _searchFuture;
    if (future == null) {
      return Center(
        child: Text('type a word and press search',
            style: AppTypography.caption()),
      );
    }
    return FutureBuilder<List<ChatMessage>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const ShimmerList(rows: 4);
        }
        if (snapshot.hasError) {
          return SocialError('${snapshot.error}');
        }
        final results = snapshot.data ?? const <ChatMessage>[];
        if (results.isEmpty) {
          return Center(
            child:
                Text('no matches', style: AppTypography.prompt(color: accent)),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
          itemCount: results.length,
          itemBuilder: (context, index) {
            final message = results[index];
            return _MessageTile(
              message: message,
              mine: false,
              accent: accent,
              onReact: () {},
              onDelete: null,
              onPlay:
                  message.track == null ? null : () => _play(message.track!),
              onReply: null,
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rooms = ref.watch(roomsProvider).asData?.value ?? const <ChatRoom>[];
    final people = ref.watch(socialPeopleProvider).asData?.value?.people ??
        const <SocialProfile>[];
    final room = rooms.where((r) => r.id == widget.roomId).firstOrNull;
    final messagesAsync = ref.watch(messagesProvider(widget.roomId));
    final accent = socialColor(room?.accent ?? '#7DCFFF', colors.accent);
    final meId = ref.watch(backendSessionProvider)?.account.id ?? -1;
    final typingNames = (room?.typing ?? const <int>[])
        .where((id) => id != meId)
        .map((id) =>
            people.where((p) => p.id == id).firstOrNull?.name ?? 'someone')
        .toList(growable: false);

    return SocialScaffold(
      title: room?.displayName ?? 'channel',
      actions: [
        PixelButton.icon(
          icon: _searching ? Icons.close : Icons.search,
          size: 40,
          iconSize: 20,
          onTap: _toggleSearch,
          tooltip: 'Search messages',
        ),
        PixelButton.icon(
          icon: Icons.share_outlined,
          size: 40,
          iconSize: 20,
          onTap: _shareRoom,
          tooltip: 'Copy channel invite',
        ),
        PixelButton.icon(
          icon: Icons.groups_outlined,
          size: 40,
          iconSize: 20,
          onTap: _showMembers,
          tooltip: 'Members',
        ),
        if (room != null)
          PixelButton.icon(
            icon: Icons.logout,
            size: 40,
            iconSize: 20,
            color: colors.cardElevated,
            iconColor: colors.red,
            onTap: _leave,
            tooltip: 'Leave channel',
          ),
      ],
      child: Column(
        children: [
          if (room?.topic.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                room!.topic,
                style: AppTypography.caption(color: colors.textSecondary),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(_error!,
                  style: AppTypography.caption(color: colors.red)),
            ),
          if (_searching)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      style: AppTypography.body(),
                      decoration: const InputDecoration(
                        hintText: 'search this channel',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                      onSubmitted: _runSearch,
                    ),
                  ),
                  const SizedBox(width: 8),
                  PixelButton.label(
                    label: 'FIND',
                    onTap: () => _runSearch(_searchCtrl.text),
                  ),
                ],
              ),
            ),
          if (_replyTo != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  Icon(Icons.reply, size: 16, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'replying to ${_replyTo!.author}: ${_replyTo!.body}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption(color: colors.textSecondary),
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(() => _replyTo = null),
                    child: const Icon(Icons.close, size: 16),
                  ),
                ],
              ),
            ),
          if (typingNames.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text('${typingNames.join(', ')} typing...',
                  style: AppTypography.caption(color: accent)),
            ),
          Expanded(
            child: _searching
                ? _searchResults(accent)
                : Stack(
                    children: [
                      messagesAsync.when(
                        loading: () =>
                            const SocialLoading(label: 'loading messages...'),
                        error: (error, _) => SocialError(
                          '$error',
                          onRetry: () =>
                              ref.invalidate(messagesProvider(widget.roomId)),
                        ),
                        data: (newest) {
                          final messages = [..._older, ...newest];
                          _maybeScroll(messages);
                          if (messages.isEmpty) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.chat_bubble_outline,
                                      size: 34, color: accent),
                                  const SizedBox(height: 8),
                                  Text('no messages yet — say hi',
                                      style:
                                          AppTypography.prompt(color: accent)),
                                ],
                              ),
                            );
                          }
                          return ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                            itemCount: messages.length + (_hasOlder ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (_hasOlder && index == 0) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Center(
                                    child: PixelButton.label(
                                      label: _loadingOlder
                                          ? 'LOADING...'
                                          : 'LOAD OLDER MESSAGES',
                                      onTap: _loadingOlder || newest.isEmpty
                                          ? null
                                          : () => _loadOlder(newest.first.id),
                                    ),
                                  ),
                                );
                              }
                              final m = messages[index - (_hasOlder ? 1 : 0)];
                              return _MessageTile(
                                message: m,
                                mine: m.senderId == meId,
                                accent: accent,
                                onReact: m.deleted ? () {} : () => _react(m),
                                onDelete: m.senderId == meId
                                    ? () => _delete(m)
                                    : null,
                                onPlay: m.track == null
                                    ? null
                                    : () => _play(m.track!),
                                onReply: m.deleted ? null : () => _reply(m),
                              );
                            },
                          );
                        },
                      ),
                      if (_hasNewer)
                        Positioned(
                          right: 16,
                          bottom: 12,
                          child: PixelButton.label(
                            label: '↓ NEW MESSAGES',
                            color: accent,
                            textColor: colors.card,
                            onTap: () {
                              if (!_scroll.hasClients) return;
                              _scroll.animateTo(
                                _scroll.position.maxScrollExtent,
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOut,
                              );
                              setState(() {
                                _atBottom = true;
                                _hasNewer = false;
                              });
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            decoration: BoxDecoration(
              color: colors.background,
              border: Border(top: BorderSide(color: colors.border, width: 2)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _composer,
                    focusNode: _composerFocus,
                    onChanged: _onComposerChanged,
                    maxLength: 2000,
                    minLines: 1,
                    maxLines: 3,
                    style: AppTypography.body(),
                    decoration: InputDecoration(
                      hintText: 'message #${room?.displayName ?? 'chat'}',
                      counterText: '',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                PixelButton.icon(
                  icon: Icons.music_note,
                  size: 44,
                  iconSize: 22,
                  color: colors.cardElevated,
                  onTap: _sending ? null : _shareTrack,
                  tooltip: 'Recommend a song',
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: _sending
                      ? Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              color: accent,
                              strokeWidth: 2.5,
                            ),
                          ),
                        )
                      : PixelButton.icon(
                          icon: Icons.send,
                          size: 44,
                          iconSize: 20,
                          color: accent,
                          iconColor: colors.card,
                          onTap: _send,
                          tooltip: 'Send',
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({
    required this.message,
    required this.mine,
    required this.accent,
    required this.onReact,
    required this.onDelete,
    required this.onPlay,
    required this.onReply,
  });

  final ChatMessage message;
  final bool mine;
  final Color accent;
  final VoidCallback onReact;
  final VoidCallback? onDelete;
  final VoidCallback? onPlay;
  final VoidCallback? onReply;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bubble = mine ? colors.cardElevated : colors.card;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.86,
        ),
        child: GestureDetector(
          onTap: onReact,
          onLongPress: onDelete,
          child: PixelCard(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            shadowOffset: const Offset(3, 3),
            color: bubble,
            borderColor: mine ? accent : colors.border,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      mine ? 'you' : message.author,
                      style: AppTypography.label(color: accent),
                    ),
                    const Spacer(),
                    Text(
                      socialClock(message.createdAt),
                      style: AppTypography.caption(color: colors.textSecondary),
                    ),
                  ],
                ),
                if (message.replyTo != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: colors.background,
                      borderRadius:
                          BorderRadius.circular(context.style.radius(6)),
                      border: Border(
                        left: BorderSide(color: accent, width: 3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(message.replyTo!.senderName,
                            style: AppTypography.label(color: accent)),
                        Text(message.replyTo!.body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption()),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                if (message.deleted)
                  Text('message deleted',
                      style: AppTypography.caption(color: colors.textSecondary))
                else ...[
                  if (message.body.isNotEmpty)
                    Text(message.body, style: AppTypography.body()),
                  if (message.track != null) ...[
                    if (message.body.isNotEmpty) const SizedBox(height: 8),
                    _TrackCard(track: message.track!, onPlay: onPlay),
                  ],
                ],
                if (message.reactions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 5,
                    children: [
                      for (final reaction in message.reactions)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: reaction.mine
                                ? accent.withValues(alpha: 0.22)
                                : colors.background,
                            borderRadius:
                                BorderRadius.circular(context.style.radius(8)),
                            border: Border.all(
                              color: reaction.mine ? accent : colors.border,
                              width: 1.5,
                            ),
                          ),
                          child: Text(
                            '${reaction.emoji} ${reaction.count}',
                            style: AppTypography.caption(
                              color:
                                  reaction.mine ? accent : colors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (!message.deleted && (onReply != null || mine)) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (onReply != null)
                        InkWell(
                          onTap: onReply,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 2, vertical: 2),
                            child: Text('REPLY',
                                style: AppTypography.caption(color: accent)),
                          ),
                        ),
                      const Spacer(),
                      if (mine && message.readBy.isNotEmpty)
                        Text('read by ${message.readBy.length}',
                            style: AppTypography.caption(
                                color: colors.textSecondary)),
                    ],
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

class _TrackCard extends ConsumerWidget {
  const _TrackCard({required this.track, required this.onPlay});

  final SharedTrack track;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final api = ref.watch(socialApiProvider);
    return GestureDetector(
      onTap: onPlay,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(context.style.radius(10)),
          border: Border.all(color: colors.border, width: 2),
        ),
        child: Row(
          children: [
            ArtworkImage(
              label: '${track.title} ${track.artist}',
              url: api == null || track.albumId == 0
                  ? null
                  : api.coverUriWithToken(track.albumId).toString(),
              size: 40,
              cacheWidth: 120,
              borderRadius:
                  BorderRadius.all(Radius.circular(context.style.radius(6))),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label()),
                  Text(track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption()),
                ],
              ),
            ),
            const Icon(Icons.play_arrow, size: 20),
          ],
        ),
      ),
    );
  }
}

class _ReactionPicker extends StatelessWidget {
  const _ReactionPicker();

  static const _emojis = ['❤️', '🔥', '😂', '👍', '😮', '😢', '🎵', '🙌'];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('react --emoji',
                style: AppTypography.prompt(color: colors.cyan)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final emoji in _emojis)
                  GestureDetector(
                    onTap: () => Navigator.pop(context, emoji),
                    child: Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.cardElevated,
                        borderRadius:
                            BorderRadius.circular(context.style.radius(10)),
                        border: Border.all(color: colors.border, width: 2),
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 24)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackPicker extends ConsumerStatefulWidget {
  const _TrackPicker({required this.tracks});

  final List<Track> tracks;

  @override
  ConsumerState<_TrackPicker> createState() => _TrackPickerState();
}

class _TrackPickerState extends ConsumerState<_TrackPicker> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final session = ref.watch(backendSessionProvider);
    final query = _query.text.toLowerCase();
    final filtered = query.isEmpty
        ? widget.tracks
        : widget.tracks
            .where((t) =>
                t.title.toLowerCase().contains(query) ||
                t.artist.toLowerCase().contains(query))
            .toList();

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _query,
                onChanged: (_) => setState(() {}),
                style: AppTypography.body(),
                decoration: const InputDecoration(
                  labelText: 'FIND A SONG TO RECOMMEND',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text('no matching songs',
                          style: AppTypography.prompt(color: colors.accent)))
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final track = filtered[index];
                        final realId =
                            session?.repository.realIdForPixelTrack(track.id);
                        return ListTile(
                          title: Text(track.title,
                              style: AppTypography.body(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          subtitle: Text(track.artist,
                              style: AppTypography.caption(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          onTap: realId == null
                              ? null
                              : () => Navigator.pop(context, realId),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MembersSheet extends ConsumerStatefulWidget {
  const _MembersSheet({
    required this.roomId,
    required this.canModerate,
    required this.meId,
  });

  final int roomId;
  final bool canModerate;
  final int meId;

  @override
  ConsumerState<_MembersSheet> createState() => _MembersSheetState();
}

class _MembersSheetState extends ConsumerState<_MembersSheet> {
  int? _kicking;
  String? _error;

  Future<void> _kick(SocialProfile person) async {
    final api = ref.read(socialApiProvider);
    if (api == null || _kicking != null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.card,
        title: Text('Kick ${person.name}?', style: AppTypography.title()),
        content: Text('They will lose access to this channel.',
            style: AppTypography.body()),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('CANCEL')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('KICK')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _kicking = person.id);
    try {
      await api.kickMember(widget.roomId, person.id);
      if (!mounted) return;
      ref.invalidate(roomMembersProvider(widget.roomId));
      ref.invalidate(roomsProvider);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _kicking = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final async = ref.watch(roomMembersProvider(widget.roomId));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('members --list',
                  style: AppTypography.prompt(color: colors.cyan)),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_error!,
                      style: AppTypography.caption(color: colors.red)),
                ),
              const SizedBox(height: 12),
              Expanded(
                child: async.when(
                  loading: () => const SocialLoading(),
                  error: (error, _) => SocialError(
                    '$error',
                    onRetry: () =>
                        ref.invalidate(roomMembersProvider(widget.roomId)),
                  ),
                  data: (members) => ListView.builder(
                    itemCount: members.length,
                    itemBuilder: (context, index) {
                      final person = members[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            SocialAvatar(person, size: 40),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(person.name,
                                      style: AppTypography.label()),
                                  StatusLine(person),
                                ],
                              ),
                            ),
                            if (widget.canModerate && person.id != widget.meId)
                              PixelButton.label(
                                label: _kicking == person.id ? '...' : 'KICK',
                                color: colors.cardElevated,
                                borderColor: colors.red,
                                textColor: colors.red,
                                onTap: _kicking == null
                                    ? () => _kick(person)
                                    : null,
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
