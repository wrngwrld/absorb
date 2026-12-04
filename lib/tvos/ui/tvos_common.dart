import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/library_provider.dart';
import '../../tv/tv_cover_tile.dart';
import '../../tv/tv_playback.dart';
import '../../utils/absorbing_list.dart';
import 'tvos_focus.dart';
import 'tvos_theme.dart';

/// 1:02:03 or 4:05.
String tvosClock(double seconds) {
  final d = Duration(seconds: seconds.isFinite ? seconds.abs().round() : 0);
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// "6 h 12 min", as the TV's book pages say it.
String tvosHm(AppLocalizations l, double seconds) {
  final d = Duration(seconds: seconds.round());
  return l.episodeDetailDurationHm(d.inHours, d.inMinutes % 60);
}

/// What a shelf entry or player shows: title, the line under it, and the
/// item's progress.
class TvosItemInfo {
  final String itemId;
  final Map<String, dynamic>? episode;
  final String title;
  final String subtitle;
  final String? narrator;
  final double progress;
  final double duration;
  final bool finished;

  const TvosItemInfo._({
    required this.itemId,
    required this.episode,
    required this.title,
    required this.subtitle,
    required this.narrator,
    required this.progress,
    required this.duration,
    required this.finished,
  });

  String get key => episode == null ? itemId : '$itemId-${episode!['id']}';
  double get secondsLeft => duration * (1 - progress);

  factory TvosItemInfo.of(LibraryProvider lib, Map<String, dynamic> item) {
    final id = item['id'] as String? ?? '';
    final episode = tvEpisodeOf(item);
    final names = tvItemNames(item);
    final media = (item['media'] as Map?)?.cast<String, dynamic>() ?? const {};
    final meta = (media['metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
    final episodeId = episode?['id'] as String?;
    final p = episodeId == null ? lib.getProgressData(id) : lib.getEpisodeProgressData(id, episodeId);
    final duration = ((episode ?? media)['duration'] as num?)?.toDouble() ??
        (p?['duration'] as num?)?.toDouble() ??
        0;
    return TvosItemInfo._(
      itemId: id,
      episode: episode,
      title: episode?['title'] as String? ?? names.title,
      subtitle: episode != null ? names.title : names.author,
      narrator: episode == null ? meta['narratorName'] as String? : null,
      progress: (p?['progress'] as num?)?.toDouble() ?? 0,
      duration: duration,
      finished: p?['isFinished'] == true,
    );
  }

  /// "Author · read by Narrator", or the show for an episode.
  String byline(AppLocalizations l) {
    final n = narrator;
    if (n == null || n.isEmpty || subtitle.isEmpty) return subtitle;
    return '$subtitle · ${l.tvNarratedBy(n)}';
  }
}

/// A cover with rounded corners, from the server or a placeholder.
class TvosCover extends StatelessWidget {
  final Map<String, dynamic> item;
  final double size;
  final double radius;

  const TvosCover({super.key, required this.item, required this.size, this.radius = 14});

  @override
  Widget build(BuildContext context) {
    final names = tvItemNames(item);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: TvCover(
          itemId: item['id'] as String?,
          title: names.title,
          author: names.author,
          // Twice the points: Apple TV 4K draws at 2×.
          width: (size * 2).round().clamp(200, 1200),
        ),
      ),
    );
  }
}

/// A cover in a shelf: lifts and tilts when the remote is on it, with its
/// progress along the bottom and the title under it.
class TvosCoverCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final double size;
  final String? subtitle;
  final VoidCallback? onSelect;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;
  final FocusNode? focusNode;
  final bool autofocus;

  const TvosCoverCard({
    super.key,
    required this.item,
    this.size = 230,
    this.subtitle,
    this.onSelect,
    this.onFocusChange,
    this.onKeyEvent,
    this.focusNode,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final info = TvosItemInfo.of(lib, item);
    final pct = info.finished ? 1.0 : info.progress;
    return SizedBox(
      width: size,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TvosFocusable(
          card: true,
          focusNode: focusNode,
          autofocus: autofocus,
          onSelect: onSelect,
          onFocusChange: onFocusChange,
          onKeyEvent: onKeyEvent,
          radius: 14,
          builder: (context, focused) => Stack(children: [
            TvosCover(item: item, size: size),
            if (pct > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
                  child: SizedBox(
                    height: 6,
                    child: Stack(fit: StackFit.expand, children: [
                      const ColoredBox(color: Color(0x59000000)),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: pct.clamp(0, 1),
                        child: const ColoredBox(color: Colors.white),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 14),
        Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvosTheme.tileTitle),
        const SizedBox(height: 4),
        Text(
          subtitle ?? info.subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TvosTheme.tileSubtitle,
        ),
      ]),
    );
  }
}

/// A thin white progress bar on glass.
class TvosProgressBar extends StatelessWidget {
  final double value;
  final double width;
  final double height;

  const TvosProgressBar({super.key, required this.value, this.width = 300, this.height = 7});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: Color(0x38FFFFFF)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0, 1),
              child: const ColoredBox(color: Colors.white),
            ),
          ]),
        ),
      );
}

/// One choice of a [showTvosChoice] list.
class TvosChoice<T> {
  final String label;
  final T value;
  const TvosChoice(this.label, this.value);
}

/// A list to pick from, floating on frosted glass over the page, as tvOS
/// shows its menus. Null when Menu closes it.
Future<T?> showTvosChoice<T>(
  BuildContext context, {
  required String title,
  required List<TvosChoice<T>> choices,
  T? selected,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 220),
    transitionBuilder: (context, anim, _, child) => FadeTransition(
      opacity: anim,
      child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(anim), child: child),
    ),
    pageBuilder: (context, _, _) => Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
          child: Container(
            width: 560,
            constraints: const BoxConstraints(maxHeight: 860),
            padding: const EdgeInsets.fromLTRB(28, 32, 28, 28),
            decoration: BoxDecoration(
              color: const Color(0x592A2F36),
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: TvosTheme.glassBorder),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 18),
                child: Text(title, style: TvosTheme.shelfTitle),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  clipBehavior: Clip.none,
                  children: [
                    for (final c in choices)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: TvosFocusable(
                          autofocus: c.value == selected || (selected == null && c == choices.first),
                          scale: 1.03,
                          restShadow: false,
                          onSelect: () => Navigator.of(context).pop(c.value),
                          builder: (context, focused) => AnimatedContainer(
                            duration: TvosTheme.focusDuration,
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                            decoration: BoxDecoration(
                              color: focused ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(children: [
                              Expanded(
                                child: Text(
                                  c.label,
                                  style: TvosTheme.body.copyWith(
                                    color: focused ? TvosTheme.background : Colors.white,
                                    fontWeight: c.value == selected ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (c.value == selected)
                                Icon(Icons.check_rounded, size: 28, color: focused ? TvosTheme.background : Colors.white),
                            ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    ),
  );
}

/// The key an Absorbing entry is stored under, for books and episodes.
String tvosKeyOf(Map<String, dynamic> item) => absorbingKeyOf(item);

/// Six covers across the title-safe width, as in the Apple TV app's grids.
const tvosGridCover = 246.0;
const tvosGridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: 6,
  crossAxisSpacing: 40,
  mainAxisSpacing: 40,
  childAspectRatio: tvosGridCover / (tvosGridCover + 84),
);

/// A tile for things that aren't books: a series, an author, a list. A
/// picture that lifts, with a name and a line under it.
class TvosTile extends StatelessWidget {
  final Widget picture;
  final String name;
  final String detail;
  final VoidCallback onSelect;
  final bool round;
  final bool autofocus;
  final double size;

  const TvosTile({
    super.key,
    required this.picture,
    required this.name,
    required this.detail,
    required this.onSelect,
    this.round = false,
    this.autofocus = false,
    this.size = tvosGridCover,
  });

  @override
  Widget build(BuildContext context) {
    final radius = round ? size / 2 : 14.0;
    return SizedBox(
      width: size,
      child: Column(
        crossAxisAlignment: round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          TvosFocusable(
            card: true,
            autofocus: autofocus,
            radius: radius,
            onSelect: onSelect,
            builder: (context, focused) => ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: SizedBox.square(dimension: size, child: picture),
            ),
          ),
          const SizedBox(height: 14),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvosTheme.tileTitle),
          const SizedBox(height: 4),
          Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvosTheme.tileSubtitle),
        ],
      ),
    );
  }
}
