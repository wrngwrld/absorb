import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../tv/tv_cover_tile.dart' show TvCover;
import '../../../widgets/absorbing_shared.dart' show CoverPlaceholder;
import '../book/tvos_book_page.dart';
import '../tvos_backdrop.dart';
import '../tvos_common.dart';
import '../tvos_focus.dart';
import '../tvos_theme.dart';

/// Space the page keeps clear for the floating tab bar.
const _barSpace = 128.0;

enum _Sort { added, listened, title, author }

enum _Section { books, series, authors, lists }

/// The Library tab: every book as a grid of covers, a page at a time as the
/// remote nears the end, plus series, authors and lists. Podcast libraries
/// are just their shows.
class TvosLibrary extends StatefulWidget {
  /// Bumped when the remote comes down from the tab bar: focus goes to the
  /// pills at the top.
  final ValueNotifier<int> focusTop;

  const TvosLibrary({super.key, required this.focusTop});

  @override
  State<TvosLibrary> createState() => _TvosLibraryState();
}

class _TvosLibraryState extends State<TvosLibrary> {
  static const _pageSize = 60;

  final _sectionFocus = {for (final s in _Section.values) s: FocusNode(debugLabel: 'tvos section ${s.name}')};
  final _sortFocus = FocusNode(debugLabel: 'tvos library sort');

  final _items = <Map<String, dynamic>>[];
  String? _libraryId;
  _Sort _sort = _Sort.added;
  _Section _section = _Section.books;
  // Each part builds the first time it's shown and then stays, so going
  // back to one keeps its place.
  final _shown = <_Section>{_Section.books};
  int _total = -1;
  int _page = 0;
  bool _loading = false;
  int _gen = 0;
  bool _onPills = false;
  String? _backdropId;

  @override
  void initState() {
    super.initState();
    widget.focusTop.addListener(_focusTop);
  }

  @override
  void didUpdateWidget(TvosLibrary old) {
    super.didUpdateWidget(old);
    if (old.focusTop != widget.focusTop) {
      old.focusTop.removeListener(_focusTop);
      widget.focusTop.addListener(_focusTop);
    }
  }

  @override
  void dispose() {
    widget.focusTop.removeListener(_focusTop);
    for (final n in _sectionFocus.values) {
      n.dispose();
    }
    _sortFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final id = context.watch<LibraryProvider>().selectedLibraryId;
    if (id != _libraryId) {
      _libraryId = id;
      _reset();
    }
  }

  void _focusTop() {
    final podcasts = context.read<LibraryProvider>().isPodcastLibrary;
    (podcasts ? _sortFocus : _sectionFocus[_section]!).requestFocus();
  }

  /// Arriving at the row of pills from the covers or the tabs lands on the
  /// pill of the part showing, wherever it sits; a pill only switches the
  /// part when OK is pressed, or the sort pill would be out of reach.
  void _pillFocus(bool has, _Section? s) {
    if (has) {
      final arriving = !_onPills;
      _onPills = true;
      if (arriving && s != null && s != _section) _sectionFocus[_section]!.requestFocus();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _onPills = _sortFocus.hasFocus || _sectionFocus.values.any((n) => n.hasFocus);
    });
  }

  void _showSection(_Section s) {
    if (s == _section) return;
    setState(() {
      _section = s;
      _shown.add(s);
      _backdropId = null;
    });
  }

  void _reset() {
    _gen++;
    _items.clear();
    _total = -1;
    _page = 0;
    _loading = false;
    _loadMore();
  }

  Future<void> _loadMore() async {
    final id = _libraryId;
    final api = context.read<AuthProvider>().apiService;
    if (id == null || api == null || _loading) return;
    if (_total >= 0 && _items.length >= _total) return;
    final gen = _gen;
    setState(() => _loading = true);
    final (sort, desc) = switch (_sort) {
      _Sort.added => ('addedAt', 1),
      _Sort.listened => ('progress', 1),
      _Sort.title => ('media.metadata.title', 0),
      _Sort.author => ('media.metadata.authorName', 0),
    };
    final data = await api.getLibraryItems(id, page: _page, limit: _pageSize, sort: sort, desc: desc);
    if (!mounted || gen != _gen) return;
    setState(() {
      _loading = false;
      if (data == null) return;
      _items.addAll((data['results'] as List? ?? const []).whereType<Map<String, dynamic>>());
      _total = (data['total'] as num?)?.toInt() ?? _items.length;
      _page++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final podcasts = context.watch<LibraryProvider>().isPodcastLibrary;
    final sortLabel = switch (_sort) {
      _Sort.added => l.tvSortAdded,
      _Sort.listened => l.tvSortListened,
      _Sort.title => l.tvSortTitle,
      _Sort.author => l.tvSortAuthor,
    };

    Widget pill(_Section s, String label) => Padding(
          padding: const EdgeInsets.only(right: 14),
          child: TvosButton(
            focusNode: _sectionFocus[s],
            label: label,
            fontSize: 22,
            prominent: _section == s,
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13),
            onFocusChange: (v) => _pillFocus(v, s),
            onSelect: () => _showSection(s),
          ),
        );

    final books = _items.isEmpty
        ? Center(
            child: _loading
                ? const CircularProgressIndicator(color: Colors.white)
                : Text(l.tvNothingHere, style: TvosTheme.subtitle),
          )
        : _Grid(
            count: _items.length,
            builder: (context, i) {
              if (i >= _items.length - 18) WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
              final item = _items[i];
              return TvosCoverCard(
                item: item,
                size: tvosGridCover,
                onFocusChange: (v) {
                  if (v && _backdropId != item['id']) setState(() => _backdropId = item['id'] as String?);
                },
                onSelect: () => openTvosBook(context, item),
              );
            },
          );

    Widget part(_Section s) => switch (s) {
          _Section.books => books,
          _Section.series => _SeriesGrid(libraryId: _libraryId),
          _Section.authors => _AuthorsGrid(libraryId: _libraryId),
          _Section.lists => const _ListsGrid(),
        };

    return Stack(fit: StackFit.expand, children: [
      TvosBackdrop(itemId: _section == _Section.books ? _backdropId : null, dim: 0.45),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, _barSpace + 8, TvosTheme.sideInset, 12),
          child: Row(children: [
            if (!podcasts) ...[
              pill(_Section.books, l.tvBooks),
              pill(_Section.series, l.libraryTabSeries),
              pill(_Section.authors, l.libraryTabAuthors),
              pill(_Section.lists, l.tvLists),
            ],
            if (_section == _Section.books || podcasts) ...[
              if (!podcasts) const SizedBox(width: 26),
              TvosButton(
                focusNode: _sortFocus,
                icon: Icons.sort_rounded,
                label: sortLabel,
                fontSize: 22,
                padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13),
                onFocusChange: (v) => _pillFocus(v, null),
                onSelect: () {
                  setState(() => _sort = _Sort.values[(_sort.index + 1) % _Sort.values.length]);
                  _reset();
                },
              ),
              const SizedBox(width: 22),
              if (_total >= 0) Text(podcasts ? l.tvPodcastCount(_total) : l.tvBookCount(_total), style: TvosTheme.small),
            ],
          ]),
        ),
        Expanded(
          child: Stack(children: [
            for (final s in _Section.values)
              if (_shown.contains(s) && (!podcasts || s == _Section.books))
                Offstage(
                  offstage: s != (podcasts ? _Section.books : _section),
                  child: ExcludeFocus(excluding: s != _section, child: part(s)),
                ),
          ]),
        ),
      ]),
    ]);
  }
}

/// A scrolling grid of tiles in the title-safe area.
class _Grid extends StatelessWidget {
  final int count;
  final IndexedWidgetBuilder builder;

  const _Grid({required this.count, required this.builder});

  @override
  Widget build(BuildContext context) => CustomScrollView(
        clipBehavior: Clip.hardEdge,
        cacheExtent: 900,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, 36, TvosTheme.sideInset, 120),
            sliver: SliverGrid.builder(
              gridDelegate: tvosGridDelegate,
              itemCount: count,
              itemBuilder: (context, i) => RepaintBoundary(child: builder(context, i)),
            ),
          ),
        ],
      );
}

Widget _loadingOr(BuildContext context, {required bool loading}) => Center(
      child: loading
          ? const CircularProgressIndicator(color: Colors.white)
          : Text(AppLocalizations.of(context)!.tvNothingHere, style: TvosTheme.subtitle),
    );

/// The library's series as covers; OK opens one in order.
class _SeriesGrid extends StatefulWidget {
  final String? libraryId;
  const _SeriesGrid({required this.libraryId});

  @override
  State<_SeriesGrid> createState() => _SeriesGridState();
}

class _SeriesGridState extends State<_SeriesGrid> {
  final _series = <Map<String, dynamic>>[];
  String? _libraryId;
  int _page = 0;
  int _total = -1;
  bool _loading = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _libraryId = widget.libraryId;
    _more();
  }

  @override
  void didUpdateWidget(_SeriesGrid old) {
    super.didUpdateWidget(old);
    if (widget.libraryId != _libraryId) {
      _libraryId = widget.libraryId;
      _gen++;
      _series.clear();
      _page = 0;
      _total = -1;
      _loading = false;
      _more();
    }
  }

  Future<void> _more() async {
    final id = _libraryId;
    final api = context.read<AuthProvider>().apiService;
    if (id == null || api == null || _loading || (_total >= 0 && _series.length >= _total)) return;
    final gen = _gen;
    setState(() => _loading = true);
    final data = await api.getLibrarySeries(id, page: _page, limit: 60, sort: 'name', desc: 0);
    if (!mounted || gen != _gen) return;
    setState(() {
      _loading = false;
      if (data == null) return;
      _series.addAll((data['results'] as List? ?? const []).whereType<Map<String, dynamic>>());
      _total = (data['total'] as num?)?.toInt() ?? _series.length;
      _page++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    if (_series.isEmpty) return _loadingOr(context, loading: _loading);
    return _Grid(
      count: _series.length,
      builder: (context, i) {
        if (i >= _series.length - 18) WidgetsBinding.instance.addPostFrameCallback((_) => _more());
        final s = _series[i];
        final books = (s['books'] as List? ?? const []).whereType<Map<String, dynamic>>().toList();
        final name = s['name'] as String? ?? '';
        final id = s['id'] as String? ?? '';
        return TvosTile(
          picture: TvCover(itemId: books.isEmpty ? null : books.first['id'] as String?, title: name, author: '', width: 500),
          name: name,
          detail: l.tvBookCount(books.length),
          onSelect: () => openTvosBooks(context, name, (c) {
            final lib = c.read<LibraryProvider>();
            final lid = _libraryId ?? lib.selectedLibraryId;
            return lid == null ? Future.value(const []) : lib.fetchBooksBySeries(lid, id);
          }),
        );
      },
    );
  }
}

/// The library's authors with their photos; OK shows their books.
class _AuthorsGrid extends StatefulWidget {
  final String? libraryId;
  const _AuthorsGrid({required this.libraryId});

  @override
  State<_AuthorsGrid> createState() => _AuthorsGridState();
}

class _AuthorsGridState extends State<_AuthorsGrid> {
  List<Map<String, dynamic>>? _authors;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_AuthorsGrid old) {
    super.didUpdateWidget(old);
    if (old.libraryId != widget.libraryId) {
      _authors = null;
      _load();
    }
  }

  Future<void> _load() async {
    final id = widget.libraryId;
    final api = context.read<AuthProvider>().apiService;
    if (id == null || api == null) return;
    final authors = await api.getLibraryAuthors(id);
    if (!mounted || id != widget.libraryId) return;
    authors.sort((a, b) => (a['name'] as String? ?? '').toLowerCase().compareTo((b['name'] as String? ?? '').toLowerCase()));
    setState(() => _authors = authors);
  }

  Future<List<Map<String, dynamic>>> _books(BuildContext context, String authorId) async {
    final author = await context.read<AuthProvider>().apiService?.getAuthorById(authorId, libraryId: widget.libraryId);
    return (author?['libraryItems'] as List? ?? const []).whereType<Map<String, dynamic>>().toList();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final authors = _authors;
    if (authors == null) return _loadingOr(context, loading: true);
    if (authors.isEmpty) return _loadingOr(context, loading: false);
    final api = context.read<AuthProvider>().apiService;
    final headers = context.read<LibraryProvider>().mediaHeaders;
    return _Grid(
      count: authors.length,
      builder: (context, i) {
        final a = authors[i];
        final id = a['id'] as String? ?? '';
        final name = a['name'] as String? ?? '';
        final placeholder = ColoredBox(
          color: const Color(0x33FFFFFF),
          child: Center(
            child: Text(
              name.isEmpty ? '?' : name.trim()[0].toUpperCase(),
              style: TvosTheme.title.copyWith(color: Colors.white),
            ),
          ),
        );
        return TvosTile(
          round: true,
          picture: a['imagePath'] == null || api == null
              ? placeholder
              : CachedNetworkImage(
                  imageUrl: api.getAuthorImageUrl(id, width: 500),
                  httpHeaders: headers,
                  fit: BoxFit.cover,
                  memCacheWidth: 500,
                  fadeInDuration: Duration.zero,
                  placeholder: (_, _) => placeholder,
                  errorWidget: (_, _, _) => placeholder,
                ),
          name: name,
          detail: l.tvBookCount((a['numBooks'] as num?)?.toInt() ?? 0),
          onSelect: () => openTvosBooks(context, name, (c) => _books(c, id)),
        );
      },
    );
  }
}

/// Collections and playlists as covers; OK shows the books in one.
class _ListsGrid extends StatefulWidget {
  const _ListsGrid();

  @override
  State<_ListsGrid> createState() => _ListsGridState();
}

class _ListsGridState extends State<_ListsGrid> {
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    final lib = context.read<LibraryProvider>();
    Future.wait([lib.loadCollections(), lib.loadPlaylists()]).whenComplete(() {
      if (mounted) setState(() => _loaded = true);
    });
  }

  static List<Map<String, dynamic>> _booksOf(Map<String, dynamic> list) {
    final collectionBooks = list['books'] as List?;
    if (collectionBooks != null) return collectionBooks.whereType<Map<String, dynamic>>().toList();
    return [
      for (final it in (list['items'] as List? ?? const []).whereType<Map>())
        if (it['libraryItem'] is Map)
          {
            ...(it['libraryItem'] as Map).cast<String, dynamic>(),
            if (it['episode'] is Map) 'recentEpisode': it['episode'],
          },
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final lib = context.watch<LibraryProvider>();
    final lists = <Map<String, dynamic>>[
      ...lib.collections.whereType<Map<String, dynamic>>(),
      ...lib.playlists.whereType<Map<String, dynamic>>(),
    ];
    if (lists.isEmpty) return _loadingOr(context, loading: !_loaded);
    return _Grid(
      count: lists.length,
      builder: (context, i) {
        final list = lists[i];
        final name = list['name'] as String? ?? '';
        final books = _booksOf(list);
        return TvosTile(
          picture: books.isEmpty
              ? CoverPlaceholder(title: name, author: '')
              : TvCover(itemId: books.first['id'] as String?, title: name, author: '', width: 500),
          name: name,
          detail: l.tvBookCount(books.length),
          onSelect: () => openTvosBooks(context, name, (_) async => books),
        );
      },
    );
  }
}
