import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../services/audio_player_service.dart';
import '../../../services/bookmark_service.dart';
import '../../../services/sleep_timer_service.dart';
import '../../../tv/tv_book_screen.dart' show openTvBook;
import '../../../tv/tv_playback.dart';
import '../../../widgets/absorb_wave_icon.dart';
import '../../../widgets/overlay_toast.dart';
import '../../tvos_app.dart' show TvosMenuRoot;
import '../../tvos_remote.dart';
import '../tvos_backdrop.dart';
import '../tvos_common.dart';
import '../tvos_focus.dart';
import '../tvos_theme.dart';

/// Opens the player for [item] (or [episode] of it) over everything, and
/// starts it when [play] is set.
Future<void> openTvosNowPlaying(
  BuildContext context,
  Map<String, dynamic> item, {
  Map<String, dynamic>? episode,
  bool play = false,
  bool fromStart = false,
  bool chapters = false,
}) {
  final shown = tvCardItem(item, episode ?? tvEpisodeOf(item));
  if (play) {
    unawaited(startTvPlayback(context, item, episode: episode ?? tvEpisodeOf(item), fromStart: fromStart));
  }
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: TvosNowPlaying.routeName),
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => TvosNowPlaying(item: shown, focusChapters: chapters, starting: play),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: ScaleTransition(
          scale: Tween(begin: 1.04, end: 1.0).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    ),
  );
}

/// The player, like Apple Music's on Apple TV: the cover and the chapters
/// side by side over the cover's colors, the scrubber and the controls
/// along the bottom.
class TvosNowPlaying extends StatefulWidget {
  static const routeName = 'tvos-now-playing';

  final Map<String, dynamic> item;
  final bool focusChapters;
  final bool starting;

  const TvosNowPlaying({super.key, required this.item, this.focusChapters = false, this.starting = false});

  @override
  State<TvosNowPlaying> createState() => _TvosNowPlayingState();
}

class _TvosNowPlayingState extends State<TvosNowPlaying> {
  final _player = AudioPlayerService();
  final _sleep = SleepTimerService();
  final _playFocus = FocusNode(debugLabel: 'tvos play');
  final _chapterScroll = ScrollController();
  final _chapterFocus = <int, FocusNode>{};
  Timer? _tick;
  Map<String, dynamic>? _full;
  late bool _starting = widget.starting;
  int _back = 10;
  int _forward = 30;

  /// A chapter picked before the book was loaded: where to go once it is.
  double? _pendingSeek;

  /// Opened from Chapters: the remote goes to the current chapter once the
  /// list is there (a shelf entry's chapters come a moment later).
  late bool _wantChapters = widget.focusChapters;

  String get _itemId => widget.item['id'] as String? ?? '';
  Map<String, dynamic>? get _episode => tvEpisodeOf(widget.item);
  String? get _episodeId => _episode?['id'] as String?;

  bool get _active =>
      _player.hasBook && _player.currentItemId == _itemId && _player.currentEpisodeId == _episodeId;

  Map<String, dynamic> get _media => ((_full ?? widget.item)['media'] as Map?)?.cast<String, dynamic>() ?? const {};

  @override
  void initState() {
    super.initState();
    _player.addListener(_changed);
    _sleep.addListener(_changed);
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) => _changed());
    PlayerSettings.getBackSkip().then((v) {
      if (mounted) setState(() => _back = v);
    });
    PlayerSettings.getForwardSkip().then((v) {
      if (mounted) setState(() => _forward = v);
    });
    _loadFull();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _playFocus.requestFocus();
      _maybeFocusChapters();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _scrubHold?.cancel();
    if (TvosRemote.instance.scrub == _scrubTo) {
      TvosRemote.instance.scrub = null;
      TvosRemote.instance.scrubEnd = null;
    }
    _player.removeListener(_changed);
    _sleep.removeListener(_changed);
    _playFocus.dispose();
    _chapterScroll.dispose();
    for (final n in _chapterFocus.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final seek = _pendingSeek;
    if (seek != null && _active && _player.totalDuration > 0) {
      _pendingSeek = null;
      unawaited(_player.seekTo(Duration(milliseconds: (seek * 1000).round())));
    }
    setState(() {});
  }

  // Shelf entries come without chapters; the full item has them.
  Future<void> _loadFull() async {
    if (_episode != null) return;
    final api = context.read<AuthProvider>().apiService;
    final full = await api?.getLibraryItem(_itemId);
    if (mounted && full != null) {
      setState(() => _full = full);
      _maybeFocusChapters();
    }
  }

  List<dynamic> get _chapters =>
      _active ? _player.chapters : (((_episode ?? _media)['chapters'] as List?) ?? const []);

  double get _total => _active
      ? _player.totalDuration
      : (((_episode ?? _media)['duration'] as num?)?.toDouble() ?? 0);

  double get _position {
    if (_active) return _player.position.inMilliseconds / 1000;
    final lib = context.read<LibraryProvider>();
    final p = _episodeId == null ? lib.getProgressData(_itemId) : lib.getEpisodeProgressData(_itemId, _episodeId!);
    return (p?['currentTime'] as num?)?.toDouble() ?? ((p?['progress'] as num?)?.toDouble() ?? 0) * _total;
  }

  static int _currentChapter(List<dynamic> chapters, double pos, double total) {
    for (var i = 0; i < chapters.length; i++) {
      final ch = chapters[i] as Map;
      final end = (ch['end'] as num?)?.toDouble() ?? total;
      if (pos < end) return i;
    }
    return chapters.isEmpty ? 0 : chapters.length - 1;
  }

  void _maybeFocusChapters() {
    if (!_wantChapters || _chapters.isEmpty) return;
    _wantChapters = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusChapter(_currentChapter(_chapters, _position, _total));
    });
  }

  FocusNode _chapterNode(int i) => _chapterFocus.putIfAbsent(i, () => FocusNode(debugLabel: 'tvos chapter $i'));

  void _focusChapter(int i) {
    if (_chapters.isEmpty) return;
    // Rows are 64pt; put the chapter a little below the top of the list.
    if (_chapterScroll.hasClients) {
      _chapterScroll.jumpTo((i * 64.0 - 64).clamp(0, _chapterScroll.position.maxScrollExtent));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _chapterNode(i).requestFocus();
    });
  }

  void _start() {
    setState(() => _starting = true);
    unawaited(startTvPlayback(context, _full ?? widget.item, episode: _episode));
  }

  void _playPause() {
    if (_active) {
      unawaited(_player.togglePlayPause(fromUi: true));
    } else {
      _start();
    }
  }

  /// Swipe-to-scrub: where the thumb has taken the scrubber, in seconds,
  /// until it lifts and the book goes there.
  double? _scrubPos;
  double _scrubStart = 0;
  double _scrubEnd = 0;
  Timer? _scrubHold;

  void _scrubTo(double dx) {
    if (!_active || _scrubEnd <= _scrubStart) return;
    final span = _scrubEnd - _scrubStart;
    // A swipe across the surface covers about a third of the chapter.
    final perPoint = (span / 1800).clamp(0.25, 2.0);
    _scrubHold?.cancel();
    setState(() => _scrubPos = ((_scrubPos ?? _position) + dx * perPoint).clamp(_scrubStart, _scrubEnd));
  }

  void _scrubDone() {
    final to = _scrubPos;
    if (to == null) return;
    _seekTo(to);
    // Held a moment, so the bar doesn't jump back before the seek lands.
    _scrubHold = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _scrubPos = null);
    });
  }

  void _seekTo(double seconds) {
    if (_active) {
      unawaited(_player.seekTo(Duration(milliseconds: (seconds * 1000).round())));
      if (!_player.isPlaying) unawaited(_player.play(fromUi: true));
    } else {
      _pendingSeek = seconds;
      _start();
    }
  }

  Future<void> _pickSpeed(AppLocalizations l) async {
    const speeds = [0.75, 0.9, 1.0, 1.1, 1.2, 1.25, 1.3, 1.4, 1.5, 1.75, 2.0, 2.5, 3.0];
    final now = _player.speed;
    final picked = await showTvosChoice<double>(
      context,
      title: l.speed,
      selected: speeds.reduce((a, b) => (a - now).abs() <= (b - now).abs() ? a : b),
      choices: [for (final s in speeds) TvosChoice(_speedLabel(s), s)],
    );
    if (picked != null && _active) await _player.setSpeed(picked);
  }

  static String _speedLabel(double s) {
    final t = s.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '').replaceFirst(RegExp(r'\.0$'), '');
    return '$t×';
  }

  Future<void> _pickSleep(AppLocalizations l) async {
    const minutes = [5, 10, 15, 30, 45, 60, 90, 120];
    final picked = await showTvosChoice<int>(
      context,
      title: l.sleepTimer,
      selected: _sleep.isActive ? null : 0,
      choices: [
        TvosChoice(l.off, 0),
        if (_chapters.isNotEmpty) TvosChoice(l.endOfChapter, -1),
        for (final m in minutes) TvosChoice(tvosHm(l, m * 60.0), m),
      ],
    );
    if (picked == null) return;
    if (picked == 0) {
      _sleep.cancelByUser();
    } else if (picked == -1) {
      _sleep.setChapterSleep(1);
    } else {
      _sleep.setTimeSleep(Duration(minutes: picked));
    }
  }

  Future<void> _bookmark(AppLocalizations l, String? chapterTitle) async {
    if (!_active) return;
    await BookmarkService().addBookmark(
      itemId: _episodeId == null ? _itemId : '$_itemId-$_episodeId',
      positionSeconds: _position,
      title: chapterTitle ?? l.bookmark,
      api: _player.currentApi,
    );
    if (mounted) showOverlayToast(context, l.bookmarkAdded, icon: Icons.bookmark_added_rounded);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    if (k == LogicalKeyboardKey.mediaPlayPause || k == LogicalKeyboardKey.mediaPlay || k == LogicalKeyboardKey.mediaPause) {
      if (event is KeyDownEvent) _playPause();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final lib = context.watch<LibraryProvider>();
    final info = TvosItemInfo.of(lib, _full ?? widget.item);
    final active = _active;
    if (active) _starting = false;
    final chapters = _chapters;
    final total = _total;
    final pos = _position;
    final chapterIdx = _currentChapter(chapters, pos, total);
    final chapter = chapters.isEmpty ? null : chapters[chapterIdx] as Map;
    final chStart = (chapter?['start'] as num?)?.toDouble() ?? 0;
    final chEnd = (chapter?['end'] as num?)?.toDouble() ?? total;
    final span = chEnd - chStart;
    _scrubStart = chStart;
    _scrubEnd = chEnd;
    final shownPos = _scrubPos ?? pos;
    final speed = active ? _player.speed : 1.0;
    final playing = active && _player.isPlaying;

    return TvosMenuRoot(
      atRoot: false,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: TvosTheme.background,
          body: Stack(fit: StackFit.expand, children: [
            TvosBackdrop(itemId: _itemId, dim: 0.3),
            Padding(
              padding: const EdgeInsets.fromLTRB(140, 110, 140, 0),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 100, offset: Offset(0, 50))],
                  ),
                  child: TvosCover(item: _full ?? widget.item, size: 560, radius: 22),
                ),
                const SizedBox(width: 100),
                Expanded(
                  child: SizedBox(
                    height: 640,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const SizedBox(height: 20),
                      Row(children: [
                        Flexible(
                          child: Text(info.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TvosTheme.title),
                        ),
                        const SizedBox(width: 20),
                        AnimatedOpacity(
                          opacity: playing ? 1 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: const AbsorbWaveIcon(size: 40, color: Colors.white),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      Text(info.byline(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: TvosTheme.subtitle),
                      if (chapters.isNotEmpty) ...[
                        const SizedBox(height: 44),
                        Text(l.chapters.toUpperCase(), style: TvosTheme.caption),
                        const SizedBox(height: 12),
                        Expanded(child: _chapterList(chapters, chapterIdx, total)),
                      ],
                    ]),
                  ),
                ),
              ]),
            ),
            Positioned(
              left: 140,
              right: 140,
              bottom: 56,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _Scrubber(
                  value: span > 0 ? ((shownPos - chStart) / span).clamp(0, 1) : 0,
                  onFocus: (v) {
                    final remote = TvosRemote.instance;
                    if (v) {
                      remote.scrub = _scrubTo;
                      remote.scrubEnd = _scrubDone;
                    } else if (remote.scrub == _scrubTo) {
                      remote.scrub = null;
                      remote.scrubEnd = null;
                    }
                  },
                  onSkip: (forward) {
                    if (!active) return;
                    if (forward) {
                      unawaited(_player.skipForward(_forward));
                    } else {
                      unawaited(_player.skipBackward(_back));
                    }
                  },
                  onSelect: _playPause,
                ),
                const SizedBox(height: 14),
                Row(children: [
                  SizedBox(width: 200, child: Text(tvosClock((shownPos - chStart) / speed), style: TvosTheme.small)),
                  Expanded(
                    child: Text(
                      chapter?['title'] as String? ?? '',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TvosTheme.small.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: Text(
                      '−${tvosClock((chEnd - pos) / speed)}',
                      textAlign: TextAlign.right,
                      style: TvosTheme.small,
                    ),
                  ),
                ]),
                const SizedBox(height: 26),
                FocusTraversalGroup(
                  child: Row(children: [
                    Expanded(
                      child: Row(children: [
                        TvosButton(label: _speedLabel(speed), onSelect: () => _pickSpeed(l)),
                        const SizedBox(width: 14),
                        TvosButton(
                          icon: Icons.bedtime_rounded,
                          label: _sleep.isActive ? _sleep.displayLabel : l.sleepTimer,
                          onSelect: () => _pickSleep(l),
                        ),
                      ]),
                    ),
                    _Transport(
                      playFocus: _playFocus,
                      playing: playing,
                      starting: _starting && !active,
                      back: _back,
                      forward: _forward,
                      onPlayPause: _playPause,
                      onBack: active ? () => _player.skipBackward(_back) : null,
                      onForward: active ? () => _player.skipForward(_forward) : null,
                      onPrevious: active ? _player.skipToPreviousChapter : null,
                      onNext: active ? _player.skipToNextChapter : null,
                    ),
                    Expanded(
                      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        if (active) ...[
                          TvosButton(
                            icon: Icons.bookmark_add_outlined,
                            label: l.bookmark,
                            onSelect: () => _bookmark(l, chapter?['title'] as String?),
                          ),
                          const SizedBox(width: 14),
                        ],
                        TvosButton(
                          label: _episodeId != null ? l.tvPodcastDetails : l.details,
                          onSelect: () => openTvBook(context, _full ?? widget.item),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _chapterList(List<dynamic> chapters, int current, double total) {
    return ShaderMask(
      // Fades rows out at the bottom instead of cutting them.
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0, 0.85, 1],
      ).createShader(r),
      blendMode: BlendMode.dstIn,
      child: ListView.builder(
        controller: _chapterScroll,
        padding: const EdgeInsets.only(bottom: 40),
        itemExtent: 64,
        itemCount: chapters.length,
        itemBuilder: (context, i) {
          final ch = chapters[i] as Map;
          final start = (ch['start'] as num?)?.toDouble() ?? 0;
          final end = (ch['end'] as num?)?.toDouble() ?? total;
          final isCurrent = i == current;
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: TvosFocusable(
              focusNode: _chapterNode(i),
              scale: 1.02,
              restShadow: false,
              onSelect: () => _seekTo(start),
              builder: (context, focused) {
                final fg = focused
                    ? TvosTheme.background
                    : i < current
                        ? TvosTheme.tertiary
                        : Colors.white;
                return AnimatedContainer(
                  duration: TvosTheme.focusDuration,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: focused ? Colors.white : (isCurrent ? const Color(0x29FFFFFF) : Colors.transparent),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        ch['title'] as String? ?? '${i + 1}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TvosTheme.body.copyWith(
                          color: fg,
                          fontWeight: isCurrent || focused ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      tvosClock(end - start),
                      style: TvosTheme.small.copyWith(color: focused ? const Color(0x9906090C) : TvosTheme.tertiary),
                    ),
                  ]),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// The progress through the chapter. Focused, it thickens and left and right
/// skip back and forward.
class _Scrubber extends StatelessWidget {
  final double value;
  final ValueChanged<bool> onSkip;
  final VoidCallback onSelect;
  final ValueChanged<bool> onFocus;

  const _Scrubber({required this.value, required this.onSkip, required this.onSelect, required this.onFocus});

  @override
  Widget build(BuildContext context) {
    return TvosFocusable(
      scale: 1,
      restShadow: false,
      onSelect: onSelect,
      onFocusChange: onFocus,
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        final k = event.logicalKey;
        if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
          onSkip(k == LogicalKeyboardKey.arrowRight);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (context, focused) => SizedBox(
        height: 28,
        child: LayoutBuilder(builder: (context, box) {
          final h = focused ? 14.0 : 8.0;
          final knob = focused ? 30.0 : 22.0;
          return Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
            AnimatedContainer(
              duration: TvosTheme.focusDuration,
              height: h,
              decoration: BoxDecoration(color: const Color(0x38FFFFFF), borderRadius: BorderRadius.circular(h / 2)),
            ),
            AnimatedContainer(
              duration: TvosTheme.focusDuration,
              width: box.maxWidth * value,
              height: h,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(h / 2)),
            ),
            AnimatedPositioned(
              duration: TvosTheme.focusDuration,
              left: box.maxWidth * value - knob / 2,
              child: AnimatedContainer(
                duration: TvosTheme.focusDuration,
                width: knob,
                height: knob,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4))],
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

class _Transport extends StatelessWidget {
  final FocusNode playFocus;
  final bool playing;
  final bool starting;
  final int back;
  final int forward;
  final VoidCallback onPlayPause;
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const _Transport({
    required this.playFocus,
    required this.playing,
    required this.starting,
    required this.back,
    required this.forward,
    required this.onPlayPause,
    this.onBack,
    this.onForward,
    this.onPrevious,
    this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    Widget glyph(IconData icon, VoidCallback? onSelect) => TvosButton(
          icon: icon,
          shape: TvosButtonShape.circle,
          size: 72,
          fontSize: 30,
          onSelect: onSelect,
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      glyph(Icons.skip_previous_rounded, onPrevious),
      const SizedBox(width: 26),
      TvosButton(label: '−$back', shape: TvosButtonShape.circle, size: 84, fontSize: 22, onSelect: onBack),
      const SizedBox(width: 26),
      TvosButton(
        focusNode: playFocus,
        shape: TvosButtonShape.circle,
        size: 112,
        fontSize: 38,
        prominent: true,
        onSelect: onPlayPause,
        iconWidget: starting
            ? const SizedBox.square(
                dimension: 36,
                child: CircularProgressIndicator(strokeWidth: 3.5, color: TvosTheme.background),
              )
            : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 52),
      ),
      const SizedBox(width: 26),
      TvosButton(label: '+$forward', shape: TvosButtonShape.circle, size: 84, fontSize: 22, onSelect: onForward),
      const SizedBox(width: 26),
      glyph(Icons.skip_next_rounded, onNext),
    ]);
  }
}
