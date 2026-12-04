import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/library_provider.dart';
import '../../../services/audio_player_service.dart';
import '../../../services/chromecast_service.dart';
import '../../../tv/tv_book_screen.dart' show openTvBook;
import '../../../tv/tv_playback.dart';
import '../../../utils/absorbing_list.dart';
import '../../../widgets/absorb_wave_icon.dart';
import '../now_playing/tvos_now_playing.dart';
import '../tvos_backdrop.dart';
import '../tvos_common.dart';
import '../tvos_focus.dart';
import '../tvos_theme.dart';

/// Room the floating tab bar takes at the top of every page.
const tvosBarSpace = 128.0;

/// One row of covers on Home.
class _Shelf {
  final String id;
  final String label;
  final List<Map<String, dynamic>> items;

  /// Continue Listening: OK opens the player rather than the book's page.
  final bool listening;

  const _Shelf(this.id, this.label, this.items, {this.listening = false});
}

/// Home, like the TV app's: the book the remote is on fills the top of the
/// screen over its own colors, with Resume beside its cover, and the shelves
/// run underneath. Moving along a shelf brings each book up top.
class TvosHome extends StatefulWidget {
  /// Bumped to put the remote on Resume, as down from the tab bar does.
  final ValueNotifier<int> focusTop;

  /// Bumped to scroll back to the top, as Menu up to the tab bar does.
  final ValueNotifier<int> scrollTop;

  const TvosHome({super.key, required this.focusTop, required this.scrollTop});

  @override
  State<TvosHome> createState() => _TvosHomeState();
}

class _TvosHomeState extends State<TvosHome> {
  final _player = AudioPlayerService();
  final _cast = ChromecastService();
  final _scroll = ScrollController();
  final _resumeFocus = FocusNode(debugLabel: 'tvos home resume');
  final _firstShelfFocus = FocusNode(debugLabel: 'tvos home first shelf');
  bool _mergeLibraries = false;

  /// The book up top, and the shelf it came from.
  Map<String, dynamic>? _hero;
  String? _heroShelf;

  @override
  void initState() {
    super.initState();
    _player.addListener(_changed);
    widget.focusTop.addListener(_focusTop);
    widget.scrollTop.addListener(_scrollTop);
    PlayerSettings.getMergeAbsorbingLibraries().then((v) {
      if (mounted && v != _mergeLibraries) setState(() => _mergeLibraries = v);
    });
  }

  @override
  void dispose() {
    _player.removeListener(_changed);
    widget.focusTop.removeListener(_focusTop);
    widget.scrollTop.removeListener(_scrollTop);
    _scroll.dispose();
    _resumeFocus.dispose();
    _firstShelfFocus.dispose();
    super.dispose();
  }

  // Playing or pausing changes what the hero says.
  bool? _wasPlaying;
  String? _wasItem;
  void _changed() {
    if (!mounted) return;
    if (_wasPlaying == _player.isPlaying && _wasItem == _player.currentItemId) return;
    _wasPlaying = _player.isPlaying;
    _wasItem = _player.currentItemId;
    setState(() {});
  }

  void _scrollTop() {
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    }
  }

  void _focusTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) {
        _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
      }
      _resumeFocus.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  List<_Shelf> _shelves(AppLocalizations l, LibraryProvider lib) {
    final listening = buildAbsorbingList(
      lib,
      player: _player,
      cast: _cast,
      mergeLibraries: _mergeLibraries,
      suppressReorder: true,
    );
    final shelves = <_Shelf>[
      if (listening.isNotEmpty) _Shelf('absorbing', l.continueListening, listening, listening: true),
    ];
    for (final raw in lib.personalizedSections) {
      if (raw is! Map) continue;
      final id = raw['id'] as String? ?? '';
      final type = raw['type'] as String? ?? '';
      // The Absorbing row already is Continue Listening; series and authors
      // come with the Library tab.
      if (id == 'continue-listening' || id == 'downloaded-books') continue;
      if (type != 'book' && type != 'podcast' && type != 'episode') continue;
      final items = [
        for (final e in (raw['entities'] as List?) ?? const [])
          if (e is Map) e.cast<String, dynamic>(),
      ];
      if (items.isNotEmpty) shelves.add(_Shelf(id, raw['label'] as String? ?? '', items));
    }
    return shelves;
  }

  void _open(_Shelf shelf, Map<String, dynamic> item, {bool play = false}) {
    if (shelf.listening || play) {
      openTvosNowPlaying(context, item, play: play);
    } else {
      openTvBook(context, item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final lib = context.watch<LibraryProvider>();
    final shelves = _shelves(l, lib);

    if (shelves.isEmpty) {
      return Stack(fit: StackFit.expand, children: [
        const TvosBackdrop(itemId: null),
        Center(
          child: lib.isLoading
              ? const CircularProgressIndicator(color: Colors.white)
              : Focus(
                  focusNode: _resumeFocus,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Text(l.tvHomeEmpty, textAlign: TextAlign.center, style: TvosTheme.subtitle),
                  ),
                ),
        ),
      ]);
    }

    // The hero stays on the book it was on while that is still around.
    var hero = _hero;
    var heroShelf = _heroShelf;
    final found = hero != null &&
        shelves.any((s) => s.id == heroShelf && s.items.any((i) => tvosKeyOf(i) == tvosKeyOf(hero!)));
    if (!found) {
      hero = shelves.first.items.first;
      heroShelf = shelves.first.id;
    }
    final heroOf = shelves.firstWhere((s) => s.id == heroShelf);

    return Stack(fit: StackFit.expand, children: [
      TvosBackdrop(itemId: hero['id'] as String?, dim: 0.25),
      ListView(
        controller: _scroll,
        padding: const EdgeInsets.only(top: tvosBarSpace, bottom: 80),
        clipBehavior: Clip.none,
        children: [
          _Hero(
            item: hero,
            shelf: heroOf,
            resumeFocus: _resumeFocus,
            onFocus: () {
              if (_scroll.hasClients && _scroll.offset > 0) {
                _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
              }
            },
            onResume: () => openTvosNowPlaying(context, hero!, play: true),
            onChapters: () => openTvosNowPlaying(context, hero!, chapters: true),
            onDetails: () => openTvBook(context, hero!),
            onDown: () => _firstShelfFocus.requestFocus(),
          ),
          for (final shelf in shelves)
            _ShelfRow(
              shelf: shelf,
              firstFocus: shelf == shelves.first ? _firstShelfFocus : null,
              onFocus: (item) {
                if (_hero != null && tvosKeyOf(_hero!) == tvosKeyOf(item) && _heroShelf == shelf.id) return;
                setState(() {
                  _hero = item;
                  _heroShelf = shelf.id;
                });
              },
              onOpen: (item, {play = false}) => _open(shelf, item, play: play),
            ),
        ],
      ),
    ]);
  }
}

class _Hero extends StatelessWidget {
  final Map<String, dynamic> item;
  final _Shelf shelf;
  final FocusNode resumeFocus;
  final VoidCallback onFocus;
  final VoidCallback onResume;
  final VoidCallback onChapters;
  final VoidCallback onDetails;

  /// Down from the buttons: always the first shelf, whatever sits below.
  final VoidCallback onDown;

  const _Hero({
    required this.item,
    required this.shelf,
    required this.resumeFocus,
    required this.onFocus,
    required this.onResume,
    required this.onChapters,
    required this.onDetails,
    required this.onDown,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final lib = context.watch<LibraryProvider>();
    final info = TvosItemInfo.of(lib, item);
    final player = AudioPlayerService();
    final playing = player.isPlaying &&
        player.currentItemId == info.itemId &&
        player.currentEpisodeId == info.episode?['id'];
    final started = info.progress > 0 && !info.finished;

    void focused(bool v) {
      if (v) onFocus();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, 16, TvosTheme.sideInset, 8),
      child: SizedBox(
        height: 440,
        child: Row(children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text(shelf.label.toUpperCase(), style: TvosTheme.caption),
                  if (playing) ...[
                    const SizedBox(width: 14),
                    const AbsorbWaveIcon(size: 24, color: Colors.white),
                  ],
                ]),
                const SizedBox(height: 16),
                // Cross-fades as the remote moves along a shelf.
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topLeft,
                    children: [...previous, ?current],
                  ),
                  child: Column(
                    key: ValueKey(tvosKeyOf(item)),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(info.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TvosTheme.hero),
                      const SizedBox(height: 14),
                      Text(info.byline(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: TvosTheme.subtitle),
                      const SizedBox(height: 26),
                      SizedBox(
                        height: 28,
                        child: started
                            ? Row(children: [
                                TvosProgressBar(value: info.progress),
                                const SizedBox(width: 18),
                                Text(l.tvTimeLeft(tvosHm(l, info.secondsLeft)), style: TvosTheme.small),
                              ])
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 36),
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, event) {
                    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowDown) {
                      return KeyEventResult.ignored;
                    }
                    onDown();
                    return KeyEventResult.handled;
                  },
                  child: Row(children: [
                    TvosButton(
                      focusNode: resumeFocus,
                      autofocus: true,
                      shape: TvosButtonShape.rounded,
                      icon: Icons.play_arrow_rounded,
                      fontSize: 26,
                      label: started ? l.tvContinue : l.tvPlay,
                      onSelect: onResume,
                      onFocusChange: focused,
                    ),
                    const SizedBox(width: 20),
                    if (info.episode == null) ...[
                      TvosButton(
                        shape: TvosButtonShape.rounded,
                        fontSize: 26,
                        label: l.chapters,
                        onSelect: onChapters,
                        onFocusChange: focused,
                      ),
                      const SizedBox(width: 20),
                    ],
                    TvosButton(
                      shape: TvosButtonShape.rounded,
                      fontSize: 26,
                      label: info.episode != null ? l.tvPodcastDetails : l.details,
                      onSelect: onDetails,
                      onFocusChange: focused,
                    ),
                  ]),
                ),
              ],
            ),
          ),
          const SizedBox(width: 80),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: DecoratedBox(
              key: ValueKey(info.itemId),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 90, offset: Offset(0, 40))],
              ),
              child: TvosCover(item: item, size: 440, radius: 24),
            ),
          ),
        ]),
      ),
    );
  }
}

class _ShelfRow extends StatelessWidget {
  final _Shelf shelf;
  final FocusNode? firstFocus;
  final ValueChanged<Map<String, dynamic>> onFocus;
  final void Function(Map<String, dynamic> item, {bool play}) onOpen;

  const _ShelfRow({required this.shelf, this.firstFocus, required this.onFocus, required this.onOpen});

  static const _tile = 230.0;

  String? _line(AppLocalizations l, LibraryProvider lib, Map<String, dynamic> item) {
    if (!shelf.listening) return null;
    final info = TvosItemInfo.of(lib, item);
    if (info.progress <= 0 || info.duration <= 0) return info.subtitle;
    return l.tvTimeLeft(tvosHm(l, info.secondsLeft));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final lib = context.read<LibraryProvider>();
    return Padding(
      padding: const EdgeInsets.only(top: 34),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: TvosTheme.sideInset),
          child: Text(shelf.label, style: TvosTheme.shelfTitle),
        ),
        SizedBox(
          height: _tile + 100,
          child: FocusTraversalGroup(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, 22, TvosTheme.sideInset, 0),
              itemCount: shelf.items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 40),
              itemBuilder: (context, i) {
                final item = shelf.items[i];
                return TvosCoverCard(
                  focusNode: i == 0 ? firstFocus : null,
                  item: item,
                  size: _tile,
                  subtitle: _line(l, lib, item),
                  onSelect: () => onOpen(item),
                  onFocusChange: (v) {
                    if (v) onFocus(item);
                  },
                  onKeyEvent: (_, event) {
                    final k = event.logicalKey;
                    if (k != LogicalKeyboardKey.mediaPlayPause && k != LogicalKeyboardKey.mediaPlay) {
                      return KeyEventResult.ignored;
                    }
                    if (event is KeyDownEvent) onOpen(item, play: true);
                    return KeyEventResult.handled;
                  },
                );
              },
            ),
          ),
        ),
      ]),
    );
  }
}

/// The item the player shows for the book playing, from the Absorbing row
/// when it is there.
Map<String, dynamic>? tvosPlayingItem(LibraryProvider lib) {
  final p = AudioPlayerService();
  final id = p.currentItemId;
  if (id == null) return null;
  final ep = p.currentEpisodeId;
  final cached = lib.absorbingItemCache[ep == null ? id : '$id-$ep'];
  final item = cached ??
      <String, dynamic>{
        'id': id,
        'media': {
          'metadata': {'title': p.currentTitle, 'authorName': p.currentAuthor},
          'duration': p.totalDuration,
        },
      };
  if (ep == null) return item;
  return tvCardItem(item, tvEpisodeOf(item) ?? {'id': ep, 'title': p.currentEpisodeTitle});
}
