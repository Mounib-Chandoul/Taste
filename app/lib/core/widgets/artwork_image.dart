import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'artwork_local.dart' if (dart.library.io) 'artwork_local_io.dart';

import '../theme/app_colors.dart';
import '../theme/app_style.dart';
import '../theme/app_typography.dart';

/// One artwork renderer for the whole app.
///
/// Every album, artist, playlist and track image goes through here so a cover
/// that is missing, still loading or fails to decode degrades to a deliberate,
/// per-item gradient with initials instead of a flat empty rectangle.
/// Network images keep token-in-query URLs (see `api.dart`) and are cached at
/// a sensible resolution so grids do not download full-size art.
class ArtworkImage extends StatelessWidget {
  const ArtworkImage({
    super.key,
    required this.label,
    this.url,
    this.localPath,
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

  /// Human-readable name used for initials and to derive a stable color.
  final String label;

  /// Authenticated cover URL (token already embedded by `ServerApi`).
  final String? url;

  /// Optional on-device artwork file (MediaStore extraction).
  final String? localPath;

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

  double? get _resolvedWidth => size ?? width;
  double? get _resolvedHeight => size ?? height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = context.style;
    // String.hashCode is randomized between Dart VM runs; a stable FNV-1a
    // hash keeps the same item the same color after a restart.
    final seed = _stableHash(label);
    final primary = colors.accentCycle[seed % colors.accentCycle.length];
    final secondary = colors.accentCycle[
        (seed ~/ colors.accentCycle.length + 3) % colors.accentCycle.length];

    final fallback = _ArtworkFallback(
      label: label,
      primary: primary,
      secondary: secondary,
      circle: circle,
      showInitials: showInitials,
      icon: icon ?? PhosphorIconsRegular.musicNotes,
      radius:
          borderRadius ?? BorderRadius.all(Radius.circular(style.radius(10))),
    );

    Widget image;
    final local = localArtworkProvider(localPath);
    final net = url;
    if (local != null) {
      image = Image(
        image: ResizeImage.resizeIfNeeded(cacheWidth, null, local),
        fit: fit,
        errorBuilder: (_, __, ___) => fallback,
      );
    } else if (net != null && net.isNotEmpty) {
      image = CachedNetworkImage(
        imageUrl: net,
        // Tokens rotate; the image bytes do not. Cache by the token-free URL
        // so a refreshed media token never re-downloads the same cover.
        cacheKey: _cacheKey(net),
        fit: fit,
        memCacheWidth: cacheWidth,
        fadeInDuration: const Duration(milliseconds: 220),
        fadeOutDuration: const Duration(milliseconds: 120),
        placeholder: (_, __) => fallback,
        errorWidget: (_, __, ___) => fallback,
      );
    } else {
      image = fallback;
    }

    final radius = circle
        ? BorderRadius.circular(999)
        : (borderRadius ?? BorderRadius.all(Radius.circular(style.radius(10))));

    Widget child = ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: _resolvedWidth,
        height: _resolvedHeight,
        child: image,
      ),
    );

    if (aspectRatio != null) {
      child = AspectRatio(
        aspectRatio: aspectRatio!,
        child: child,
      );
    }

    return RepaintBoundary(child: child);
  }
}

String _cacheKey(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return url;
  final query = Map<String, String>.from(uri.queryParameters)..remove('token');
  return uri.replace(queryParameters: query.isEmpty ? null : query).toString();
}

int _stableHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash = (hash ^ unit) * 0x01000193;
  }
  return hash & 0x7fffffff;
}

class _ArtworkFallback extends StatelessWidget {
  const _ArtworkFallback({
    required this.label,
    required this.primary,
    required this.secondary,
    required this.circle,
    required this.showInitials,
    required this.icon,
    required this.radius,
  });

  final String label;
  final Color primary;
  final Color secondary;
  final bool circle;
  final bool showInitials;
  final IconData icon;
  final BorderRadius radius;

  static String _initials(String value) {
    final words = value.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return '♪';
    if (words.length == 1) {
      return words.first
          .substring(0, words.first.length > 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${words.first[0]}${words.elementAt(1)[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = circle ? BoxShape.circle : BoxShape.rectangle;
    return Container(
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: circle ? null : radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            primary.withValues(alpha: 0.55),
            secondary.withValues(alpha: 0.30),
            colors.cardElevated,
          ],
        ),
        border: Border.all(
          color: primary.withValues(alpha: 0.45),
          width: 1.5,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: 0.16,
            child: Icon(icon, size: 34, color: colors.textPrimary),
          ),
          if (showInitials)
            Text(
              _initials(label),
              style: AppTypography.pixel(
                size: 15,
                color: colors.textPrimary,
              ),
            ),
        ],
      ),
    );
  }
}
