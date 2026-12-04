import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../tv/tv_home_screen.dart' show TvPlayRequest, tvPlayerRequest;
import '../../../tv/tv_cover_tile.dart' show tvItemNames;
import '../../tvos_app.dart' show TvosMenuRoot;
import '../tvos_backdrop.dart';
import '../tvos_common.dart';
import '../tvos_focus.dart';
import '../tvos_theme.dart';

/// A book's or podcast's page, over the page it was opened from.
Future<void> openTvosBook(BuildContext context, Map<String, dynamic> item) {
  final id = item['id'] as String?;
  if (id == null) return Future.value();
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => TvosBookPage(itemId: id, preview: item),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    ),
  );
}

/// A group of books (a series, an author, a list) as a grid under its name.
Future<void> openTvosBooks(
  BuildContext context,
  String title,
  Future<List<Map<String, dynamic>>> Function(BuildContext context) load,
) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => TvosBooksPage(title: title, load: load),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    ),
  );
}

/// The cover, the facts about the book and Play; a podcast lists its
/// episodes below.
class TvosBookPage extends StatefulWidget {
  final String itemId;
  final Map<String, dynamic> preview;

  const TvosBookPage({super.key, required this.itemId, required this.preview});

  @override
  State<TvosBookPage> createState() => _TvosBookPageState();
}

class _TvosBookPageState extends State<TvosBookPage> {
  Map<String, dynamic>? _item;
  final _scroll = ScrollController();

  Map<String, dynamic> get _shown => _item ?? widget.preview;
  Map<String, dynamic> get _media => (_shown['media'] as Map?)?.cast<String, dynamic>() ?? const {};
  Map<String, dynamic> get _meta => (_media['metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
  bool get _isPodcast => _shown['mediaType'] == 'podcast';

  Map<String, dynamic>? get _series {
    final series = _meta['series'];
    if (series is List && series.isNotEmpty && series.first is Map) {
      final s = (series.first as Map).cast<String, dynamic>();
      return s['id'] == null ? null : s;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final full = await context.read<AuthProvider>().apiService?.getLibraryItem(widget.itemId);
    if (mounted && full != null) setState(() => _item = full);
  }

  bool get _hasAudio {
    // Until the full item is in, assume it plays rather than flash "No audio".
    if (_isPodcast || _item == null) return true;
    final tracks = _media['tracks'] as List?;
    final files = _media['audioFiles'] as List?;
    final duration = (_media['duration'] as num?)?.toDouble() ?? 0;
    return (tracks?.isNotEmpty ?? false) || (files?.isNotEmpty ?? false) || duration > 0;
  }

  /// The shell closes this page and opens the player on the book.
  void _play({Map<String, dynamic>? episode, bool fromStart = false}) {
    tvPlayerRequest.value = TvPlayRequest(_shown, episode: episode, fromStart: fromStart);
  }

  static String _plainText(String html) => html
      .replaceAll(RegExp(r'<br\s*/?>|</(p|div|li|h\d)>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final lib = context.watch<LibraryProvider>();
    final names = tvItemNames(_shown);
    final narrator = _meta['narratorName'] as String? ?? '';
    final series = _meta['seriesName'] as String? ?? '';
    final description = _plainText(_meta['description'] as String? ?? '');
    final duration = (_media['duration'] as num?)?.toDouble() ?? 0;
    final progress = lib.getProgressData(widget.itemId);
    final pct = (progress?['progress'] as num?)?.toDouble() ?? 0;
    final finished = progress?['isFinished'] == true;
    final started = !_isPodcast && pct > 0 && !finished;
    final genres = ((_meta['genres'] as List?) ?? const []).whereType<String>().take(3).join(', ');
    final episodes = _isPodcast
        ? ((_media['episodes'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    episodes.sort((a, b) => ((b['publishedAt'] as num?) ?? 0).compareTo((a['publishedAt'] as num?) ?? 0));

    final facts = <String>[
      if (series.isNotEmpty) series,
      if (narrator.isNotEmpty) l.tvNarratedBy(narrator),
      if (duration > 0) tvosHm(l, duration),
      if (genres.isNotEmpty) genres,
    ];
    final status = finished
        ? l.tvFinished
        : started && duration > 0
            ? l.tvTimeLeft(tvosHm(l, duration * (1 - pct)))
            : null;

    return TvosMenuRoot(
      atRoot: false,
      child: Theme(
        data: TvosTheme.material(Theme.of(context)),
        child: Scaffold(
          backgroundColor: TvosTheme.background,
          body: Stack(fit: StackFit.expand, children: [
            TvosBackdrop(itemId: widget.itemId, dim: 0.3),
            CustomScrollView(
              controller: _scroll,
              clipBehavior: Clip.none,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, 96, TvosTheme.sideInset, 0),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 60, offset: Offset(0, 30))],
                        ),
                        child: TvosCover(item: _shown, size: 520, radius: 20),
                      ),
                      const SizedBox(width: 80),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(names.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: TvosTheme.title),
                          const SizedBox(height: 14),
                          Text(names.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvosTheme.subtitle),
                          if (facts.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(facts.join('  ·  '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TvosTheme.small),
                          ],
                          if (status != null) ...[
                            const SizedBox(height: 22),
                            Row(children: [
                              if (started) ...[
                                TvosProgressBar(value: pct, width: 300),
                                const SizedBox(width: 18),
                              ],
                              Text(status, style: TvosTheme.small),
                            ]),
                          ],
                          const SizedBox(height: 36),
                          if (!_isPodcast)
                            Wrap(spacing: 18, runSpacing: 18, children: [
                              TvosButton(
                                autofocus: true,
                                prominent: true,
                                icon: Icons.play_arrow_rounded,
                                label: _hasAudio ? (started ? l.tvContinue : l.tvPlay) : l.tvNoAudio,
                                onSelect: _hasAudio ? () => _play() : null,
                              ),
                              if (_hasAudio && (started || finished))
                                TvosButton(
                                  icon: Icons.replay_rounded,
                                  label: l.tvStartOver,
                                  onSelect: () => _play(fromStart: true),
                                ),
                              if (_series != null)
                                TvosButton(
                                  icon: Icons.collections_bookmark_rounded,
                                  label: l.tvMoreInSeries,
                                  onSelect: () => openTvosBooks(
                                    context,
                                    _series!['name'] as String? ?? '',
                                    (c) => _seriesBooks(c, _series!['id'] as String? ?? ''),
                                  ),
                                ),
                            ]),
                          if (description.isNotEmpty) ...[
                            const SizedBox(height: 36),
                            _Description(text: description, autofocus: _isPodcast, maxHeight: _isPodcast ? 150 : 270),
                          ],
                        ]),
                      ),
                    ]),
                  ),
                ),
                if (_isPodcast) ...[
                  const SliverToBoxAdapter(child: SizedBox(height: 56)),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: TvosTheme.sideInset),
                    sliver: SliverList.builder(
                      itemCount: episodes.length,
                      itemBuilder: (context, i) {
                        final e = episodes[i];
                        return _EpisodeRow(
                          episode: e,
                          autofocus: i == 0,
                          progress: lib.getEpisodeProgressData(widget.itemId, e['id'] as String? ?? ''),
                          onSelect: () => _play(episode: e),
                        );
                      },
                    ),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          ]),
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _seriesBooks(BuildContext context, String seriesId) {
    final lib = context.read<LibraryProvider>();
    final id = (_shown['libraryId'] as String?) ?? lib.selectedLibraryId;
    if (id == null) return Future.value(const []);
    return lib.fetchBooksBySeries(id, seriesId);
  }
}

/// A description the remote can read through: it takes focus, up and down
/// scroll it, and past either end focus moves on.
class _Description extends StatefulWidget {
  final String text;
  final double maxHeight;
  final bool autofocus;

  const _Description({required this.text, required this.maxHeight, this.autofocus = false});

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || !_scroll.hasClients) return KeyEventResult.ignored;
    final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!down && !up) return KeyEventResult.ignored;
    final pos = _scroll.position;
    if (down && pos.pixels >= pos.maxScrollExtent - 1) return KeyEventResult.ignored;
    if (up && pos.pixels <= pos.minScrollExtent + 1) return KeyEventResult.ignored;
    _scroll.animateTo(
      (pos.pixels + (down ? 1 : -1) * widget.maxHeight * 0.6).clamp(pos.minScrollExtent, pos.maxScrollExtent),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => TvosFocusable(
        autofocus: false,
        scale: 1.02,
        radius: 20,
        restShadow: false,
        onKeyEvent: _onKey,
        builder: (context, focused) => AnimatedContainer(
          duration: TvosTheme.focusDuration,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
          decoration: BoxDecoration(
            color: focused ? const Color(0x2EFFFFFF) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            child: SingleChildScrollView(
              controller: _scroll,
              physics: const NeverScrollableScrollPhysics(),
              child: Text(widget.text, style: TvosTheme.body.copyWith(height: 1.4, fontWeight: FontWeight.w400)),
            ),
          ),
        ),
      );
}

class _EpisodeRow extends StatelessWidget {
  final Map<String, dynamic> episode;
  final Map<String, dynamic>? progress;
  final bool autofocus;
  final VoidCallback onSelect;

  const _EpisodeRow({required this.episode, required this.progress, required this.autofocus, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final finished = progress?['isFinished'] == true;
    final pct = (progress?['progress'] as num?)?.toDouble() ?? 0;
    final published = (episode['publishedAt'] as num?)?.toInt();
    final date = published == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(DateTime.fromMillisecondsSinceEpoch(published));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TvosFocusable(
        autofocus: autofocus,
        scale: 1.025,
        radius: 20,
        restShadow: false,
        onSelect: onSelect,
        builder: (context, focused) {
          final fg = focused ? TvosTheme.background : Colors.white;
          final dim = focused ? const Color(0x99000000) : TvosTheme.secondary;
          return AnimatedContainer(
            duration: TvosTheme.focusDuration,
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 22),
            decoration: BoxDecoration(
              color: focused ? Colors.white : TvosTheme.glass,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: focused ? Colors.white : TvosTheme.glassBorder),
            ),
            child: Row(children: [
              Icon(finished ? Icons.check_circle_rounded : Icons.play_circle_outline_rounded, size: 40, color: fg),
              const SizedBox(width: 24),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    episode['title'] as String? ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TvosTheme.body.copyWith(color: fg, fontWeight: FontWeight.w600),
                  ),
                  if (date != null) ...[
                    const SizedBox(height: 4),
                    Text(date, style: TvosTheme.tileSubtitle.copyWith(color: dim)),
                  ],
                ]),
              ),
              if (!finished && pct > 0) ...[
                TvosProgressBar(value: pct, width: 120, height: 6),
                const SizedBox(width: 24),
              ],
              Text(
                tvosHm(l, (episode['duration'] as num?)?.toDouble() ?? 0),
                style: TvosTheme.small.copyWith(color: dim),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// A group's books as a grid under its name.
class TvosBooksPage extends StatefulWidget {
  final String title;
  final Future<List<Map<String, dynamic>>> Function(BuildContext context) load;

  const TvosBooksPage({super.key, required this.title, required this.load});

  @override
  State<TvosBooksPage> createState() => _TvosBooksPageState();
}

class _TvosBooksPageState extends State<TvosBooksPage> {
  List<Map<String, dynamic>>? _books;

  @override
  void initState() {
    super.initState();
    widget.load(context).then((b) {
      if (mounted) setState(() => _books = b);
    }).catchError((_) {
      if (mounted) setState(() => _books = const []);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final books = _books;
    return TvosMenuRoot(
      atRoot: false,
      child: Theme(
        data: TvosTheme.material(Theme.of(context)),
        child: Scaffold(
          backgroundColor: TvosTheme.background,
          body: Stack(fit: StackFit.expand, children: [
            const TvosBackdrop(itemId: null),
            if (books == null)
              const Center(child: CircularProgressIndicator(color: Colors.white))
            else
              CustomScrollView(clipBehavior: Clip.none, slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, 80, TvosTheme.sideInset, 40),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                      Flexible(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvosTheme.title)),
                      const SizedBox(width: 24),
                      Text(l.tvBookCount(books.length), style: TvosTheme.subtitle),
                    ]),
                  ),
                ),
                if (books.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: Text(l.tvNothingHere, style: TvosTheme.subtitle)),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, 24, TvosTheme.sideInset, 120),
                    sliver: SliverGrid.builder(
                      gridDelegate: tvosGridDelegate,
                      itemCount: books.length,
                      itemBuilder: (context, i) => TvosCoverCard(
                        item: books[i],
                        size: tvosGridCover,
                        autofocus: i == 0,
                        onSelect: () => openTvosBook(context, books[i]),
                      ),
                    ),
                  ),
              ]),
          ]),
        ),
      ),
    );
  }
}
