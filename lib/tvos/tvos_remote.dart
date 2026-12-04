import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../services/audio_player_service.dart';

enum _Axis { horizontal, vertical }

/// The Siri Remote on Apple TV.
///
/// The tvOS engine turns presses on the remote's ring and clickpad into
/// arrow and select keys by itself. Swipes on its touch surface, and the
/// Play/Pause button (caught in tvos/Runner/AppDelegate.swift), arrive on
/// the `flutter/gamepadtouchevent` channel instead:
///
///  - a swipe becomes arrow keys, one per focus step, so the touch surface
///    moves focus the way the native tvOS focus engine does;
///  - Play/Pause becomes a media key for whatever has focus (the Absorbing
///    row opens and plays its book, as on Android TV), and toggles playback
///    when nothing there takes it.
///
/// The swipe pricing is ported from Plezy's AppleTvRemoteTouchService
/// (github.com/edde746/plezy, GPL-3.0), which measured it against the native
/// focus engine: one step costs the focused control's extent along the
/// swipe plus ~155pt of touch travel, steps repeat no faster than every
/// 60ms during a drag, and a fast lift after a sustained drag glides at most
/// one more step.
class TvosRemote {
  TvosRemote._();
  static final instance = TvosRemote._();

  static const _channel = BasicMessageChannel<Object?>('flutter/gamepadtouchevent', JSONMessageCodec());

  /// Where the thumb rests on the touch surface while it is down, from
  /// (-1, -1) to (1, 1) around where it landed; zero when lifted. The
  /// focused card tilts toward it, as on the tvOS home screen.
  final touch = ValueNotifier<Offset>(Offset.zero);
  static const _tiltTravel = 260.0;

  /// While set, a horizontal swipe calls this with how far the thumb moved
  /// (touch points) instead of stepping focus: the scrubber's swipe-to-scrub.
  /// [scrubEnd] hears the lift.
  void Function(double dx)? scrub;
  VoidCallback? scrubEnd;
  double _scrubX = 0;
  bool _scrubbing = false;

  static const _repeatInterval = Duration(milliseconds: 60);
  static const _fallbackStep = 400.0;
  static const _stepExtraTravel = 155.0;
  static const _minStep = 200.0;
  static const _maxStep = 700.0;
  static const _axisSwitchRatio = 1.5;
  static const _glideDelay = Duration(milliseconds: 70);
  static const _glideVelocity = 2000.0;
  static const _glideMinSteps = 2;
  static const _velocityWindow = Duration(milliseconds: 100);

  bool _started = false;
  bool _active = false;
  double _startX = 0, _startY = 0, _anchorX = 0, _anchorY = 0;
  _Axis? _lastAxis;
  DateTime? _lastStepAt;
  LogicalKeyboardKey? _lastKey;
  int _steps = 0;
  final _samples = <({DateTime t, double x, double y})>[];
  Timer? _glide;

  void start() {
    if (_started) return;
    _started = true;
    _channel.setMessageHandler((message) async {
      if (message is Map) _handle(message);
      return null;
    });
  }

  /// A message as the remote's channel would bring it (the debug remote).
  void handleMessage(Map<Object?, Object?> m) => _handle(m);

  void _handle(Map<Object?, Object?> m) {
    final x = (m['x'] as num?)?.toDouble();
    final y = (m['y'] as num?)?.toDouble();
    switch (m['type']) {
      case 'started':
        if (x != null && y != null) _begin(x, y);
      case 'move':
        if (x != null && y != null) _move(x, y);
      case 'ended':
        // The lift frame's own position is unreliable (a finger pivots as it
        // lifts), so only the recorded samples decide a glide.
        _end();
      case 'cancelled':
        _reset();
      case 'play_pause':
        _playPause();
    }
  }

  // ------------------------------------------------------------ swipes ---

  void _begin(double x, double y) {
    _cancelGlide();
    _active = true;
    _scrubX = x;
    _scrubbing = false;
    _startX = _anchorX = x;
    _startY = _anchorY = y;
    _lastAxis = null;
    _lastStepAt = null;
    _lastKey = null;
    _steps = 0;
    _samples
      ..clear()
      ..add((t: DateTime.now(), x: x, y: y));
  }

  void _move(double x, double y) {
    if (!_active) return;
    touch.value = Offset(
      ((x - _startX) / _tiltTravel).clamp(-1.0, 1.0),
      ((y - _startY) / _tiltTravel).clamp(-1.0, 1.0),
    );
    if (scrub != null) {
      if (!_scrubbing && (x - _startX).abs() > 30 && (x - _startX).abs() > (y - _startY).abs()) _scrubbing = true;
      if (_scrubbing) {
        scrub!(x - _scrubX);
        _scrubX = x;
        return;
      }
    }
    final now = DateTime.now();
    _samples.add((t: now, x: x, y: y));
    _samples.removeWhere((s) => s.t.isBefore(now.subtract(_velocityWindow)));

    final last = _lastStepAt;
    if (last != null && now.difference(last) < _repeatInterval) {
      // Travel during the cooldown never banks toward the next step, or a
      // flick's tail would fire a second one.
      _anchorX = x;
      _anchorY = y;
      return;
    }

    final dx = _anchorX - x;
    final dy = _anchorY - y;
    final (stepX, stepY) = _stepTravel();
    final axis = _axisFor(x, y, dx.abs() / stepX, dy.abs() / stepY, stepX, stepY);
    if (axis == null) return;

    final key = axis == _Axis.horizontal
        ? (dx >= 0 ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight)
        : (dy >= 0 ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowDown);
    _press(key);
    _anchorX = x;
    _anchorY = y;
    _lastAxis = axis;
    _lastStepAt = now;
    _steps = key == _lastKey ? _steps + 1 : 1;
    _lastKey = key;
  }

  /// Which axis covered a whole step, if any. Once a swipe has a direction,
  /// the other axis only takes over when clearly dominant, so drift does
  /// not zig-zag it.
  _Axis? _axisFor(double x, double y, double progressX, double progressY, double stepX, double stepY) {
    if (progressX < 1 && progressY < 1) return null;
    final candidate = progressX >= progressY ? _Axis.horizontal : _Axis.vertical;
    final last = _lastAxis;
    if (last == null || candidate == last) return candidate;
    final totalX = (_startX - x).abs() / stepX;
    final totalY = (_startY - y).abs() / stepY;
    double pick(_Axis a, double h, double v) => a == _Axis.horizontal ? h : v;
    if (pick(candidate, totalX, totalY) >= pick(last, totalX, totalY) * _axisSwitchRatio &&
        pick(candidate, progressX, progressY) >= pick(last, progressX, progressY) * _axisSwitchRatio) {
      return candidate;
    }
    return pick(last, progressX, progressY) >= 1 ? last : null;
  }

  /// Touch travel that costs one focus step on each axis, from the size of
  /// the focused control.
  (double, double) _stepTravel() {
    final rect = _focusedRect();
    double price(double extent) => (!extent.isFinite || extent <= 0)
        ? _fallbackStep
        : (extent + _stepExtraTravel).clamp(_minStep, _maxStep).toDouble();
    if (rect == null) return (_fallbackStep, _fallbackStep);
    return (price(rect.width), price(rect.height));
  }

  static Rect? _focusedRect() {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode) return null;
    final box = node.context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = node.rect;
    if (!rect.isFinite || rect.isEmpty) return null;
    // A row or page that takes the remote as a whole is about screen sized;
    // it prices no better than the fallback.
    final screen = WidgetsBinding.instance.platformDispatcher.views.first;
    final logical = screen.physicalSize / screen.devicePixelRatio;
    if (rect.width >= logical.width * 0.9 && rect.height >= logical.height * 0.5) return null;
    return rect;
  }

  void _end() {
    if (_scrubbing) {
      _scrubbing = false;
      _reset();
      scrubEnd?.call();
      return;
    }
    final key = _lastKey;
    final glide = _shouldGlide();
    _reset();
    if (key != null && glide) {
      _glide = Timer(_glideDelay, () {
        _glide = null;
        _press(key);
      });
    }
  }

  bool _shouldGlide() {
    final key = _lastKey;
    final axis = _lastAxis;
    if (key == null || axis == null || _samples.length < 2 || _steps < _glideMinSteps) return false;
    final a = _samples.first, b = _samples.last;
    final dt = b.t.difference(a.t).inMicroseconds / Duration.microsecondsPerSecond;
    if (dt <= 0) return false;
    final v = axis == _Axis.horizontal ? (b.x - a.x) / dt : (b.y - a.y) / dt;
    final toward = axis == _Axis.horizontal
        ? (v < 0 ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight)
        : (v < 0 ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowDown);
    return toward == key && v.abs() >= _glideVelocity;
  }

  void _cancelGlide() {
    _glide?.cancel();
    _glide = null;
  }

  void _reset() {
    _active = false;
    touch.value = Offset.zero;
    _lastAxis = null;
    _lastStepAt = null;
    _lastKey = null;
    _steps = 0;
    _samples.clear();
  }

  // ------------------------------------------------------- play/pause ---

  void _playPause() {
    _press(LogicalKeyboardKey.mediaPlayPause, onUnhandled: () {
      final player = AudioPlayerService();
      if (player.hasBook) unawaited(player.togglePlayPause());
    });
  }

  // --------------------------------------------------------- dispatch ---

  static final _physical = {
    LogicalKeyboardKey.arrowUp: PhysicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown: PhysicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft: PhysicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight: PhysicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.mediaPlayPause: PhysicalKeyboardKey.mediaPlayPause,
  };

  /// A key press for the focused widget, after the frame settles so a
  /// route pushed by the previous step already holds focus. The press walks
  /// up the focus tree as a hardware key would.
  void _press(LogicalKeyboardKey key, {VoidCallback? onUnhandled}) {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      SchedulerBinding.instance.scheduleFrame();
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      FocusManager.instance.applyFocusChangesIfNeeded();
      final focus = FocusManager.instance.primaryFocus;
      final physical = _physical[key]!;
      final now = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);
      final handled = focus != null &&
          _dispatch(focus, KeyDownEvent(physicalKey: physical, logicalKey: key, timeStamp: now));
      if (focus != null) {
        _dispatch(focus, KeyUpEvent(physicalKey: physical, logicalKey: key, timeStamp: now));
      }
      if (!handled) onUnhandled?.call();
    });
  }

  static bool _dispatch(FocusNode from, KeyEvent event) {
    for (FocusNode? node = from; node != null; node = node.parent) {
      final handler = node.onKeyEvent;
      if (handler == null) continue;
      final result = handler(node, event);
      if (result == KeyEventResult.handled) return true;
      if (result == KeyEventResult.skipRemainingHandlers) return false;
    }
    return false;
  }
}
