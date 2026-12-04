import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../tv/tv_keyboard.dart';
import '../book/tvos_book_page.dart';
import '../tvos_backdrop.dart';
import '../tvos_common.dart';
import '../tvos_focus.dart';
import '../tvos_theme.dart';

const _barSpace = 128.0;

/// The Search tab: a search box that opens the keyboard, and the results as
/// covers below.
class TvosSearch extends StatefulWidget {
  /// Bumped when the remote comes down from the tab bar: focus goes to the box.
  final ValueNotifier<int> focusTop;

  const TvosSearch({super.key, required this.focusTop});

  @override
  State<TvosSearch> createState() => _TvosSearchState();
}

class _TvosSearchState extends State<TvosSearch> {
  final _query = TextEditingController();
  final _firstResult = FocusNode(debugLabel: 'tvos first result');
  final _boxFocus = FocusNode(debugLabel: 'tvos search box');
  Timer? _debounce;
  List<Map<String, dynamic>> _results = const [];
  bool _searching = false;
  bool _jumpWhenFound = false;
  int _gen = 0;
  String? _backdropId;

  @override
  void initState() {
    super.initState();
    widget.focusTop.addListener(_focusBox);
  }

  void _focusBox() => _boxFocus.requestFocus();

  @override
  void dispose() {
    widget.focusTop.removeListener(_focusBox);
    _boxFocus.dispose();
    _debounce?.cancel();
    _query.dispose();
    _firstResult.dispose();
    super.dispose();
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _search);
    setState(() {});
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    final api = context.read<AuthProvider>().apiService;
    final libId = context.read<LibraryProvider>().selectedLibraryId;
    final gen = ++_gen;
    if (q.isEmpty || api == null || libId == null) {
      setState(() {
        _results = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    var data = await api.searchLibrary(libId, q, limit: 40);
    if (data == null && mounted && gen == _gen) data = await api.searchLibrary(libId, q, limit: 40);
    if (!mounted || gen != _gen) return;
    final found = <Map<String, dynamic>>[];
    for (final group in ['book', 'podcast']) {
      for (final r in (data?[group] as List? ?? const [])) {
        final item = r is Map ? (r['libraryItem'] ?? r) : null;
        if (item is Map<String, dynamic>) found.add(item);
      }
    }
    setState(() {
      _results = found;
      _searching = false;
    });
    if (_jumpWhenFound && found.isNotEmpty) {
      _jumpWhenFound = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _firstResult.requestFocus();
      });
    }
  }

  Future<void> _type() async {
    final l = AppLocalizations.of(context)!;
    final result = await showTvKeyboard(
      context,
      controller: _query,
      search: true,
      hint: l.tvSearchHint,
      onChanged: _changed,
    );
    if (!mounted) return;
    if (result == TvKeyboardResult.done) {
      _debounce?.cancel();
      _jumpWhenFound = true;
      _search();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final text = _query.text;
    return Stack(fit: StackFit.expand, children: [
      TvosBackdrop(itemId: _backdropId, dim: 0.45),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, _barSpace + 8, TvosTheme.sideInset, 12),
          child: SizedBox(
            width: 820,
            child: TvosFocusable(
              focusNode: _boxFocus,
              scale: 1.03,
              radius: 999,
              restShadow: false,
              onSelect: _type,
              builder: (context, focused) => AnimatedContainer(
                duration: TvosTheme.focusDuration,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
                decoration: BoxDecoration(
                  color: focused ? Colors.white : TvosTheme.glass,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: focused ? Colors.white : TvosTheme.glassBorder),
                ),
                child: Row(children: [
                  Icon(Icons.search_rounded, size: 34, color: focused ? TvosTheme.background : Colors.white),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Text(
                      text.isEmpty ? l.tvSearchHint : text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TvosTheme.body.copyWith(
                        fontSize: 28,
                        color: focused
                            ? (text.isEmpty ? const Color(0x99000000) : TvosTheme.background)
                            : (text.isEmpty ? TvosTheme.secondary : Colors.white),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
        Expanded(
          child: _results.isEmpty
              ? Center(
                  child: _searching
                      ? const CircularProgressIndicator(color: Colors.white)
                      : Text(text.trim().isEmpty ? '' : l.tvNothingHere, style: TvosTheme.subtitle),
                )
              : CustomScrollView(clipBehavior: Clip.hardEdge, cacheExtent: 900, slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, 36, TvosTheme.sideInset, 120),
                    sliver: SliverGrid.builder(
                      gridDelegate: tvosGridDelegate,
                      itemCount: _results.length,
                      itemBuilder: (context, i) {
                        final item = _results[i];
                        return RepaintBoundary(
                          child: TvosCoverCard(
                            item: item,
                            size: tvosGridCover,
                            focusNode: i == 0 ? _firstResult : null,
                            onFocusChange: (v) {
                              if (v && _backdropId != item['id']) setState(() => _backdropId = item['id'] as String?);
                            },
                            onSelect: () => openTvosBook(context, item),
                          ),
                        );
                      },
                    ),
                  ),
                ]),
        ),
      ]),
    ]);
  }
}
