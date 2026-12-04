import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import 'tvos_theme.dart';

/// The cover of [itemId], blurred out to fill the screen behind everything,
/// the way Apple Music and the TV app color their pages.
///
/// Cheap: the server sends a tiny copy of the cover, which is stretched
/// and blurred once and kept as a picture; changing books cross-fades.
class TvosBackdrop extends StatelessWidget {
  final String? itemId;

  /// How dark the wash over the colors is, 0 to 1.
  final double dim;

  const TvosBackdrop({super.key, required this.itemId, this.dim = 0.35});

  @override
  Widget build(BuildContext context) {
    final lib = context.read<LibraryProvider>();
    final url = itemId == null ? null : lib.getCoverUrl(itemId, width: 64);
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: TvosTheme.background),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 700),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
        child: url == null || url.isEmpty
            ? const SizedBox.expand(key: ValueKey('none'))
            : RepaintBoundary(
                key: ValueKey(url),
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 90, sigmaY: 90, tileMode: TileMode.mirror),
                  child: Transform.scale(
                    scale: 1.25,
                    child: CachedNetworkImage(
                      imageUrl: url,
                      httpHeaders: lib.mediaHeaders,
                      memCacheWidth: 12,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                      fadeInDuration: Duration.zero,
                      placeholder: (_, _) => const SizedBox.expand(),
                      errorWidget: (_, _, _) => const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
      ),
      // Dark enough for white text on even a pale cover.
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: dim),
              Colors.black.withValues(alpha: dim + 0.12),
              Colors.black.withValues(alpha: (dim + 0.4).clamp(0, 1)),
            ],
            stops: const [0, 0.5, 1],
          ),
        ),
      ),
    ]);
  }
}
