import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/core.dart';
import '../../data/models/models.dart';
import '../providers/app_providers.dart';

/// Track artwork that also understands songs from the phone's MediaStore.
///
/// Server tracks use their album cover URL; local tracks use the embedded
/// cover extracted by [localArtworkProvider]. Everything else falls back to
/// the shared deterministic [ArtworkImage] gradient.
class TrackArtwork extends ConsumerWidget {
  const TrackArtwork({
    super.key,
    required this.track,
    this.width,
    this.height,
    this.size,
    this.aspectRatio,
    this.borderRadius,
    this.circle = false,
    this.fit = BoxFit.cover,
    this.showInitials = true,
    this.icon,
    this.cacheWidth = 320,
  });

  final Track track;
  final double? width;
  final double? height;
  final double? size;
  final double? aspectRatio;
  final BorderRadius? borderRadius;
  final bool circle;
  final BoxFit fit;
  final bool showInitials;
  final IconData? icon;
  final int cacheWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localId = track.id.startsWith('local:')
        ? int.tryParse(track.id.substring(6))
        : null;
    final localUri = localId == null
        ? null
        : ref.watch(localArtworkProvider(localId)).asData?.value;
    final localPath =
        localUri?.scheme == 'file' ? localUri!.toFilePath() : null;
    final url = localPath == null && track.albumArtUrl.isNotEmpty
        ? track.albumArtUrl
        : null;

    return ArtworkImage(
      label: '${track.title} ${track.artist}',
      url: url,
      localPath: localPath,
      width: width,
      height: height,
      size: size,
      aspectRatio: aspectRatio,
      borderRadius: borderRadius,
      circle: circle,
      fit: fit,
      showInitials: showInitials,
      icon: icon,
      cacheWidth: cacheWidth,
    );
  }
}
