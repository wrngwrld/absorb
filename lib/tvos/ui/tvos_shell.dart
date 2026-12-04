import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/audio_player_service.dart';
import '../../tv/tv_home_screen.dart' show tvFocusTabs, tvPlayerRequest;
import '../../tv/tv_night_mode.dart';
import '../../tv/tv_search_screen.dart';
import '../../tv/tv_shell.dart' show TvSettingsPage, tvSettingsTop;
import '../../widgets/absorb_wave_icon.dart';
import '../../widgets/remote_ok.dart';
import '../tvos_app.dart';
import 'home/tvos_home.dart';
import 'library/tvos_library.dart';
import 'now_playing/tvos_now_playing.dart';
import 'tvos_backdrop.dart';
import 'tvos_common.dart';
import 'tvos_focus.dart';
import 'tvos_theme.dart';

enum _Tab { home, library, search, settings }

/// The Apple TV app once signed in: a frosted tab bar floating at the top,
/// which hides as a page scrolls, over pages that run edge to edge.
///
/// Menu works as on tvOS: from a page it goes up to the tab bar, from
/// another tab back to Home, and from Home's tab to the Apple TV home screen.
class TvosShell extends StatefulWidget {
  const TvosShell({super.key});

  @override
  State<TvosShell> createState() => _TvosShellState();
}

class _TvosShellState extends State<TvosShell> {
  _Tab _tab = _Tab.home;
  final _tabFocus = {for (final t in _Tab.values) t: FocusNode(debugLabel: 'tvos tab ${t.name}')};
  final _playingFocus = FocusNode(debugLabel: 'tvos bar playing');
  final _pickerFocus = FocusNode(debugLabel: 'tvos bar library');
  final _barScope = FocusScopeNode(debugLabel: 'tvos bar');
  final _homeTop = ValueNotifier<int>(0);
  final _homeScrollTop = ValueNotifier<int>(0);
  final _libraryTop = ValueNotifier<int>(0);
  final _player = AudioPlayerService();
  bool _barFocused = false;
  bool _scrolled = false;
  bool _hadBook = false;

  @override
  void initState() {
    super.initState();
    tvPlayerRequest.addListener(_onPlayRequest);
    tvFocusTabs.addListener(_focusBar);
    _player.addListener(_onPlayer);
    _hadBook = _player.hasBook;
    RemoteOk.globalHold = _openPlaying;
    TvAutoNight.start();
    TvosTopShelf.instance.attach(context.read<LibraryProvider>(), context.read<AuthProvider>());
  }

  @override
  void dispose() {
    tvPlayerRequest.removeListener(_onPlayRequest);
    tvFocusTabs.removeListener(_focusBar);
    _player.removeListener(_onPlayer);
    TvosTopShelf.instance.detach();
    if (RemoteOk.globalHold == _openPlaying) RemoteOk.globalHold = null;
    for (final n in _tabFocus.values) {
      n.dispose();
    }
    _playingFocus.dispose();
    _pickerFocus.dispose();
    _barScope.dispose();
    _homeTop.dispose();
    _homeScrollTop.dispose();
    _libraryTop.dispose();
    super.dispose();
  }

  // The bar's Now Playing pill comes and goes with the book loaded.
  void _onPlayer() {
    if (_player.hasBook != _hadBook && mounted) setState(() => _hadBook = _player.hasBook);
  }

  /// Play from a book's page or the Top Shelf: the player, over Home.
  void _onPlayRequest() {
    final r = tvPlayerRequest.value;
    if (r == null) return;
    tvPlayerRequest.value = null;
    final nav = Navigator.of(context);
    nav.popUntil((route) => route.isFirst);
    _show(_Tab.home);
    openTvosNowPlaying(context, r.item, episode: r.episode, play: r.play, fromStart: r.fromStart);
  }

  /// Hold OK anywhere: the player for the book playing.
  bool _openPlaying() {
    final item = tvosPlayingItem(context.read<LibraryProvider>());
    if (item == null || !mounted) return false;
    final nav = Navigator.of(context);
    var open = false;
    nav.popUntil((route) {
      open = route.settings.name == TvosNowPlaying.routeName;
      return route.isFirst || open;
    });
    if (!open) openTvosNowPlaying(context, item);
    return true;
  }

  void _focusBar() {
    setState(() => _scrolled = false);
    _homeScrollTop.value++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tabFocus[_tab]!.requestFocus();
    });
  }

  void _show(_Tab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _scrolled = false;
    });
  }

  /// Down from the bar: the page's first control.
  void _focusPage() {
    switch (_tab) {
      case _Tab.home:
        _homeTop.value++;
      case _Tab.library:
        _libraryTop.value++;
      case _Tab.settings:
        tvSettingsTop.requestFocus();
      case _Tab.search:
        _tabFocus[_tab]!.focusInDirection(TraversalDirection.down);
    }
  }

  void _onBack(bool didPop, Object? _) {
    if (didPop) return;
    if (!_barFocused) {
      _focusBar();
    } else if (_tab != _Tab.home) {
      _show(_Tab.home);
      _focusBar();
    }
  }

  /// Up with nowhere left to go in a page lands on its tab.
  KeyEventResult _onPageKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowUp) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return KeyEventResult.ignored;
    if (!focused.focusInDirection(TraversalDirection.up)) {
      _focusBar();
      return KeyEventResult.handled;
    }
    // A move up that left the page lands on the page's own tab.
    Future.microtask(() {
      final now = FocusManager.instance.primaryFocus;
      if (now != null && _barScope.hasFocus && !_tabFocus[_tab]!.hasPrimaryFocus) _focusBar();
    });
    return KeyEventResult.handled;
  }

  List<FocusNode> get _barOrder => [
        for (final t in _Tab.values) _tabFocus[t]!,
        if (_playingFocus.context != null) _playingFocus,
        if (_pickerFocus.context != null) _pickerFocus,
      ];

  KeyEventResult _onBarKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    final order = _barOrder;
    final at = order.indexWhere((n) => n.hasPrimaryFocus);
    if (at < 0) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      final next = at + (k == LogicalKeyboardKey.arrowRight ? 1 : -1);
      if (next >= 0 && next < order.length) order[next].requestFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      _focusPage();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  Future<void> _pickLibrary(AppLocalizations l) async {
    final lib = context.read<LibraryProvider>();
    final libraries = lib.libraries.whereType<Map>().toList();
    final picked = await showTvosChoice<String>(
      context,
      title: l.tvLibraries,
      selected: lib.selectedLibraryId,
      choices: [
        for (final x in libraries)
          if (x['id'] is String) TvosChoice('${x['name'] ?? ''}', x['id'] as String),
      ],
    );
    if (picked == null || picked == lib.selectedLibraryId || !mounted) return;
    _show(_Tab.home);
    await lib.selectLibrary(picked);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final scrolled = n.metrics.pixels > 24;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final lib = context.watch<LibraryProvider>();
    final current = lib.libraries.whereType<Map>().where((x) => x['id'] == lib.selectedLibraryId).firstOrNull;
    final playingItem = _hadBook ? tvosPlayingItem(lib) : null;
    final barShown = _barFocused || !_scrolled;

    Widget page(_Tab t) => switch (t) {
          _Tab.home => TvosHome(focusTop: _homeTop, scrollTop: _homeScrollTop),
          _Tab.library => TvosLibrary(focusTop: _libraryTop),
          _Tab.search => const _OldPage(child: TvSearchScreen()),
          _Tab.settings => const _OldPage(child: TvSettingsPage()),
        };

    return TvosMenuRoot(
      atRoot: _tab == _Tab.home && _barFocused,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: _onBack,
        child: Theme(
          data: TvosTheme.material(Theme.of(context)),
          child: Scaffold(
            backgroundColor: TvosTheme.background,
            body: Stack(fit: StackFit.expand, children: [
              Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: _onPageKey,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: FocusTraversalGroup(
                    child: Stack(fit: StackFit.expand, children: [
                      for (final t in _Tab.values)
                        Offstage(
                          offstage: t != _tab,
                          child: TickerMode(
                            enabled: t == _tab,
                            child: ExcludeFocus(excluding: t != _tab, child: page(t)),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: AnimatedSlide(
                  offset: barShown ? Offset.zero : const Offset(0, -1.4),
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: barShown ? 1 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: FocusScope(
                      node: _barScope,
                      onFocusChange: (v) => setState(() => _barFocused = v),
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onKeyEvent: _onBarKey,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, TvosTheme.topInset, TvosTheme.sideInset, 0),
                          child: Stack(alignment: Alignment.center, children: [
                            _TabBar(children: [
                              for (final (t, label) in [
                                (_Tab.home, l.tvHome),
                                (_Tab.library, l.tvLibrary),
                                (_Tab.search, l.tvSearch),
                                (_Tab.settings, l.appShellSettingsTab),
                              ])
                                _TabItem(
                                  focusNode: _tabFocus[t]!,
                                  label: label,
                                  selected: _tab == t,
                                  onFocus: () => _show(t),
                                ),
                            ]),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                if (playingItem != null)
                                  _BarPill(
                                    focusNode: _playingFocus,
                                    icon: const AbsorbWaveIcon(size: 22, color: Colors.white),
                                    label: TvosItemInfo.of(lib, playingItem).title,
                                    onSelect: _openPlaying,
                                  ),
                                if (lib.libraries.length > 1) ...[
                                  const SizedBox(width: 12),
                                  _BarPill(
                                    focusNode: _pickerFocus,
                                    icon: const Icon(Icons.unfold_more_rounded, size: 26, color: Colors.white),
                                    label: '${current?['name'] ?? l.tvLibraries}',
                                    onSelect: () => _pickLibrary(l),
                                  ),
                                ],
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The Android TV pages not yet redone for Apple TV, over the dark canvas.
class _OldPage extends StatelessWidget {
  final Widget child;
  const _OldPage({required this.child});

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        const TvosBackdrop(itemId: null),
        Padding(padding: const EdgeInsets.only(top: tvosBarSpace), child: child),
      ]);
}

/// The frosted capsule the tabs sit in.
class _TabBar extends StatelessWidget {
  final List<Widget> children;
  const _TabBar({required this.children});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: TvosTheme.glass,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: TvosTheme.glassBorder),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      );
}

/// A tab: white when the remote is on it, lighter glass when it's the page
/// showing. Tabs switch as the remote moves along the bar, as on tvOS.
class _TabItem extends StatelessWidget {
  final FocusNode focusNode;
  final String label;
  final bool selected;
  final VoidCallback onFocus;

  const _TabItem({required this.focusNode, required this.label, required this.selected, required this.onFocus});

  @override
  Widget build(BuildContext context) => TvosFocusable(
        focusNode: focusNode,
        scale: 1.06,
        radius: 999,
        restShadow: false,
        onFocusChange: (v) {
          if (v) onFocus();
        },
        onSelect: onFocus,
        builder: (context, focused) => AnimatedContainer(
          duration: TvosTheme.focusDuration,
          padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 12),
          decoration: BoxDecoration(
            color: focused ? Colors.white : (selected ? const Color(0x38FFFFFF) : Colors.transparent),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TvosTheme.label.copyWith(
              color: focused ? TvosTheme.background : (selected ? Colors.white : TvosTheme.secondary),
              fontWeight: focused || selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      );
}

class _BarPill extends StatelessWidget {
  final FocusNode focusNode;
  final Widget icon;
  final String label;
  final VoidCallback onSelect;

  const _BarPill({required this.focusNode, required this.icon, required this.label, required this.onSelect});

  @override
  Widget build(BuildContext context) => TvosFocusable(
        focusNode: focusNode,
        scale: 1.06,
        radius: 999,
        restShadow: false,
        onSelect: onSelect,
        builder: (context, focused) => ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child: AnimatedContainer(
              duration: TvosTheme.focusDuration,
              constraints: const BoxConstraints(maxWidth: 360),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
              decoration: BoxDecoration(
                color: focused ? Colors.white : TvosTheme.glass,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: focused ? Colors.white : TvosTheme.glassBorder),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ColorFiltered(
                  colorFilter: ColorFilter.mode(focused ? TvosTheme.background : Colors.white, BlendMode.srcIn),
                  child: icon,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TvosTheme.label.copyWith(
                      fontSize: 22,
                      color: focused ? TvosTheme.background : Colors.white,
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}
