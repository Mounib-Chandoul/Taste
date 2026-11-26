import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../../core/core.dart';
import '../../../data/models/models.dart';
import '../../providers/app_providers.dart';
import '../../widgets/color_picker_sheet.dart';
import 'social_widgets.dart';

/// Full profile customization: identity, status, colors, presence, privacy.
/// Everything is saved to the user's own server — never to a cloud account.
class ProfileEditorScreen extends ConsumerWidget {
  const ProfileEditorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(socialProfileProvider);
    return SocialScaffold(
      title: 'edit profile',
      child: async.when(
        loading: () => const SocialLoading(label: 'loading profile...'),
        error: (error, _) => SocialError(
          '$error',
          onRetry: () => ref.invalidate(socialProfileProvider),
        ),
        data: (profile) {
          if (profile == null) {
            return const SocialError('Connect to a server to edit a profile.');
          }
          return _ProfileForm(key: ValueKey(profile.id), profile: profile);
        },
      ),
    );
  }
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({required this.profile, super.key});

  final SocialProfile profile;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  late final TextEditingController _name;
  late final TextEditingController _bio;
  late final TextEditingController _status;
  late final TextEditingController _emoji;
  late String _accent;
  late String _banner;
  late String _presence;
  int _statusMinutes = 0;
  int _initialStatusMinutes = 0;
  bool _friendsOnly = false;
  Uint8List? _avatarBytes;
  bool _removeAvatar = false;
  bool _busy = false;
  String? _message;

  static const _emojis = [
    '🎵',
    '🎧',
    '🔥',
    '🌙',
    '☕',
    '🎮',
    '💤',
    '🎸',
    '✨',
    '🚗',
    '📚',
    '⚡',
  ];

  /// -1 means "leave the current expiry alone" so editing an unrelated field
  /// never silently shortens or clears a live status.
  static const _durations = <int, String>{
    -1: 'keep current',
    0: 'no expiry',
    15: '15 minutes',
    30: '30 minutes',
    60: '1 hour',
    240: '4 hours',
    1440: '24 hours',
    10080: '7 days',
  };

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _name = TextEditingController(text: p.displayName);
    _bio = TextEditingController(text: p.bio);
    _status = TextEditingController(text: p.statusText);
    _emoji = TextEditingController(text: p.statusEmoji);
    _accent = p.accent;
    _banner = p.banner;
    _presence = p.presence;
    _friendsOnly = p.friendsOnly;
    final remaining =
        (p.statusUntil - DateTime.now().millisecondsSinceEpoch / 1000) / 60;
    if (remaining > 0) {
      // Keep the server's exact expiry until the user explicitly picks a new
      // duration; rounding it down here would clear/alter it on any save.
      _statusMinutes = -1;
      _initialStatusMinutes = -1;
    } else {
      _statusMinutes = 0;
      _initialStatusMinutes = 0;
    }
  }

  /// Computed from the form state so every field change is covered without
  /// having to thread a dirty callback through all the controls.
  bool get _dirty {
    final p = widget.profile;
    return _name.text != p.displayName ||
        _bio.text != p.bio ||
        _status.text != p.statusText ||
        _emoji.text != p.statusEmoji ||
        _statusMinutes != _initialStatusMinutes ||
        _accent != p.accent ||
        _banner != p.banner ||
        _presence != p.presence ||
        _friendsOnly != p.friendsOnly ||
        _avatarBytes != null ||
        _removeAvatar;
  }

  void _applyProfile(SocialProfile p) {
    _name.text = p.displayName;
    _bio.text = p.bio;
    _status.text = p.statusText;
    _emoji.text = p.statusEmoji;
    _accent = p.accent;
    _banner = p.banner;
    _presence = p.presence;
    _friendsOnly = p.friendsOnly;
    _avatarBytes = null;
    _removeAvatar = false;
    final remaining =
        (p.statusUntil - DateTime.now().millisecondsSinceEpoch / 1000) / 60;
    _statusMinutes = remaining > 0 ? -1 : 0;
    _initialStatusMinutes = _statusMinutes;
  }

  void _discard() {
    _applyProfile(widget.profile);
    setState(() => _message = null);
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    _status.dispose();
    _emoji.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    try {
      final source = await showModalBottomSheet<ImageSource>(
        context: context,
        backgroundColor: context.colors.card,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Take a photo'),
                onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
              ),
            ],
          ),
        ),
      );
      if (source == null || !mounted) return;
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: source,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 85,
      );
      if (file == null) return;
      final raw = await file.readAsBytes();
      final decoded = img.decodeImage(raw);
      final bytes = decoded == null
          ? raw
          : img.encodeJpg(
              img.copyResizeCropSquare(decoded, size: 256),
              quality: 82,
            );
      if (!mounted) return;
      setState(() {
        // Cache the decoded bytes once; the preview no longer base64-decodes
        // a ~200 KB string on every rebuild.
        _avatarBytes = bytes;
        _removeAvatar = false;
        _message = 'Avatar ready — tap SAVE to upload.';
      });
    } catch (e) {
      if (mounted) setState(() => _message = 'Could not read that image: $e');
    }
  }

  Future<void> _pickColor(bool isAccent) async {
    final colors = context.colors;
    final picked = await showColorPicker(
      context: context,
      initial: socialColor(isAccent ? _accent : _banner, colors.accent),
      title: isAccent ? 'PROFILE ACCENT' : 'BANNER COLOR',
    );
    if (!mounted || picked == null) return;
    final hex =
        '#${(picked.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    setState(() {
      if (isAccent) {
        _accent = hex;
      } else {
        _banner = hex;
      }
    });
  }

  Future<void> _save() async {
    final api = ref.read(socialApiProvider);
    if (api == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (_avatarBytes != null) {
        await api.uploadAvatar(
          'data:image/jpeg;base64,${base64Encode(_avatarBytes!)}',
        );
      } else if (_removeAvatar) {
        await api.removeAvatar();
      }
      final patch = <String, dynamic>{
        'display_name': _name.text.trim(),
        'bio': _bio.text.trim(),
        'status_text': _status.text.trim(),
        'status_emoji': _emoji.text.trim(),
        if (_statusMinutes >= 0) 'status_minutes': _statusMinutes,
        'accent': _accent,
        'banner': _banner,
        'presence': _presence,
        'friends_only': _friendsOnly,
      };
      final saved = await api.updateSocialProfile(patch);
      if (!mounted) return;
      ref.invalidate(socialProfileProvider);
      ref.invalidate(socialPeopleProvider);
      ref.invalidate(friendsProvider);
      ref.invalidate(roomsProvider);
      // Reset form state from the server response so DISCARD and the preview
      // don't linger after a successful save.
      _applyProfile(saved);
      setState(() => _message = 'Saved to your server.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile saved')),
      );
    } catch (e) {
      if (mounted) setState(() => _message = 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = socialColor(_accent, colors.accent);
    final banner = socialColor(_banner, colors.cardElevated);
    final p = widget.profile;

    return PopScope(
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) {
          setState(() => _message = 'Unsaved changes — save or discard first.');
        }
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // Banner + avatar header -------------------------------------------
          PixelCard(
            padding: EdgeInsets.zero,
            shadowOffset: const Offset(4, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 92,
                  decoration: BoxDecoration(
                    color: banner,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(context.style.radius(14)),
                      topRight: Radius.circular(context.style.radius(14)),
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: PixelButton.label(
                        label: 'BANNER',
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        onTap: () => _pickColor(false),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Transform.translate(
                        offset: const Offset(0, -22),
                        child: Container(
                          decoration: BoxDecoration(
                            color: colors.card,
                            borderRadius:
                                BorderRadius.circular(context.style.radius(14)),
                            border: Border.all(color: accent, width: 2.5),
                          ),
                          padding: const EdgeInsets.all(3),
                          child: _removeAvatar
                              ? Icon(Icons.person_outline,
                                  size: 30, color: colors.textSecondary)
                              : _avatarBytes == null
                                  ? SocialAvatar(p,
                                      size: 62, showPresence: false)
                                  : ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                          context.style.radius(10)),
                                      child: Image.memory(
                                        _avatarBytes!,
                                        width: 62,
                                        height: 62,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: PixelButton.label(
                          label: 'CHANGE AVATAR',
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          onTap: _pickAvatar,
                        ),
                      ),
                      if (p.avatarUrl.isNotEmpty || _avatarBytes != null) ...[
                        const SizedBox(width: 8),
                        PixelButton.icon(
                          icon: Icons.delete_outline,
                          size: 38,
                          iconSize: 18,
                          color: colors.red,
                          tooltip: 'Remove avatar',
                          onTap: () => setState(() {
                            _avatarBytes = null;
                            _removeAvatar = true;
                            _message = 'Avatar will be removed when you save.';
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          _Field(label: 'DISPLAY NAME', controller: _name, maxLength: 48),
          const SizedBox(height: 12),
          _Field(
            label: 'BIO',
            controller: _bio,
            maxLength: 280,
            maxLines: 3,
          ),
          const SizedBox(height: 18),

          Text('STATUS',
              style: AppTypography.label(color: colors.textSecondary)),
          const SizedBox(height: 8),
          PixelCard(
            shadowOffset: const Offset(3, 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('EMOJI',
                    style: AppTypography.caption(color: colors.textSecondary)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final emoji in _emojis)
                      GestureDetector(
                        onTap: () => setState(() =>
                            _emoji.text = _emoji.text == emoji ? '' : emoji),
                        child: Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _emoji.text == emoji
                                ? colors.cardElevated
                                : colors.card,
                            borderRadius:
                                BorderRadius.circular(context.style.radius(8)),
                            border: Border.all(
                              color:
                                  _emoji.text == emoji ? accent : colors.border,
                              width: 2,
                            ),
                          ),
                          child:
                              Text(emoji, style: const TextStyle(fontSize: 18)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _emoji,
                  maxLength: 16,
                  style: AppTypography.body(),
                  decoration: const InputDecoration(
                    labelText: 'CUSTOM EMOJI',
                    hintText: '🎵',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _status,
                  maxLength: 120,
                  style: AppTypography.body(),
                  decoration: const InputDecoration(
                    labelText: 'WHAT ARE YOU DOING?',
                    hintText: 'listening to M83',
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('EXPIRES',
                        style:
                            AppTypography.caption(color: colors.textSecondary)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _statusMinutes,
                        decoration: const InputDecoration(
                          isDense: true,
                          border: UnderlineInputBorder(),
                        ),
                        style: AppTypography.body(),
                        dropdownColor: colors.card,
                        items: [
                          for (final entry in _durations.entries)
                            DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value,
                                  style: AppTypography.body()),
                            ),
                        ],
                        onChanged: (value) =>
                            setState(() => _statusMinutes = value ?? 0),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          Text('APPEARANCE',
              style: AppTypography.label(color: colors.textSecondary)),
          const SizedBox(height: 8),
          PixelCard(
            shadowOffset: const Offset(3, 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final swatch in AppColors.accentChoices)
                  _swatchRow(swatch),
                const SizedBox(height: 10),
                Text('BANNER',
                    style: AppTypography.caption(color: colors.textSecondary)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in <Color>[
                      colors.cyan,
                      colors.purple,
                      colors.blue,
                      colors.green,
                      colors.yellow,
                      colors.red,
                      colors.cardElevated,
                    ])
                      GestureDetector(
                        onTap: () => setState(() => _banner =
                            '#${(preset.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}'),
                        child: Container(
                          width: 34,
                          height: 22,
                          decoration: BoxDecoration(
                            color: preset,
                            borderRadius:
                                BorderRadius.circular(context.style.radius(5)),
                            border: Border.all(
                              color: _banner ==
                                      '#${(preset.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}'
                                  ? colors.textPrimary
                                  : colors.border,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: PixelButton.label(
                        label: 'ACCENT · $_accent',
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 8),
                        color: colors.cardElevated,
                        textColor: accent,
                        onTap: () => _pickColor(true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          Text('PRESENCE',
              style: AppTypography.label(color: colors.textSecondary)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final value in const ['online', 'away', 'dnd', 'invisible'])
                PixelButton.label(
                  label: value.toUpperCase(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  color: _presence == value ? colors.cardElevated : colors.card,
                  textColor: _presence == value ? accent : colors.textSecondary,
                  onTap: () => setState(() => _presence = value),
                ),
            ],
          ),
          const SizedBox(height: 18),

          PixelCard(
            shadowOffset: const Offset(3, 3),
            child: SwitchListTile(
              value: _friendsOnly,
              onChanged: (value) => setState(() => _friendsOnly = value),
              title: Text('Friends only', style: AppTypography.body()),
              subtitle: Text(
                'Hide bio, status and avatar from people who are not your friends.',
                style: AppTypography.caption(),
              ),
              activeThumbColor: accent,
            ),
          ),
          const SizedBox(height: 20),

          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _message!,
                style: AppTypography.caption(
                    color: _message!.startsWith('Save failed')
                        ? colors.red
                        : colors.green),
              ),
            ),
          if (_dirty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PixelButton.label(
                label: 'DISCARD CHANGES',
                onTap: _busy ? null : _discard,
              ),
            ),
          PixelButton.label(
            label: _busy ? 'SAVING...' : 'SAVE PROFILE',
            color: accent,
            textColor: colors.card,
            onTap: _busy ? null : _save,
          ),
        ],
      ),
    );
  }

  Widget _swatchRow(Color swatch) {
    final colors = context.colors;
    final selected = _accent ==
        '#${(swatch.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    return GestureDetector(
      onTap: () => setState(() {
        _accent =
            '#${(swatch.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
      }),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? colors.cardElevated : Colors.transparent,
          borderRadius: BorderRadius.circular(context.style.radius(8)),
          border:
              Border.all(color: selected ? swatch : colors.border, width: 2),
        ),
        child: Row(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: swatch,
                border: Border.all(color: colors.border),
              ),
            ),
            const SizedBox(width: 10),
            Text(swatch.toARGB32().toRadixString(16).toUpperCase(),
                style: AppTypography.caption()),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.maxLength,
    this.maxLines = 1,
  });

  final String label;
  final TextEditingController controller;
  final int maxLength;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLength: maxLength,
      maxLines: maxLines,
      style: AppTypography.body(),
      decoration: InputDecoration(labelText: label),
    );
  }
}
