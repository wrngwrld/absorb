import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tvos_remote.dart';
import 'tvos_theme.dart';

bool _isSelect(LogicalKeyboardKey k) =>
    k == LogicalKeyboardKey.select ||
    k == LogicalKeyboardKey.enter ||
    k == LogicalKeyboardKey.numpadEnter ||
    k == LogicalKeyboardKey.gameButtonA;

/// Something the remote can land on. It lifts when focused: grows, casts a
/// deeper shadow and, for cards, tilts toward the thumb on the touch
/// surface with a glare across it, like the tvOS home screen.
class TvosFocusable extends StatefulWidget {
  final Widget Function(BuildContext context, bool focused) builder;
  final VoidCallback? onSelect;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;
  final FocusNode? focusNode;
  final bool autofocus;
  final double scale;
  final double radius;

  /// A cover or poster: tilts and shines when focused.
  final bool card;

  /// A shadow under it at rest too, not only when focused.
  final bool restShadow;

  const TvosFocusable({
    super.key,
    required this.builder,
    this.onSelect,
    this.onFocusChange,
    this.onKeyEvent,
    this.focusNode,
    this.autofocus = false,
    this.scale = TvosTheme.focusScale,
    this.radius = 14,
    this.card = false,
    this.restShadow = true,
  });

  @override
  State<TvosFocusable> createState() => _TvosFocusableState();
}

class _TvosFocusableState extends State<TvosFocusable> {
  bool _focused = false;
  bool _pressed = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final own = widget.onKeyEvent?.call(node, event);
    if (own != null && own != KeyEventResult.ignored) return own;
    if (!_isSelect(event.logicalKey) || widget.onSelect == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      setState(() => _pressed = true);
    } else if (event is KeyUpEvent) {
      if (_pressed) {
        setState(() => _pressed = false);
        widget.onSelect!();
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final scale = _focused ? (_pressed ? widget.scale - 0.03 : widget.scale) : 1.0;
    Widget child = widget.builder(context, _focused);
    if (widget.card) {
      child = _Tilt(active: _focused, radius: widget.radius, child: child);
    }
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      onFocusChange: (v) {
        setState(() {
          _focused = v;
          if (!v) _pressed = false;
        });
        widget.onFocusChange?.call(v);
      },
      child: GestureDetector(
        onTap: widget.onSelect,
        child: AnimatedScale(
          scale: scale,
          duration: TvosTheme.focusDuration,
          curve: TvosTheme.focusCurve,
          child: AnimatedContainer(
            duration: TvosTheme.focusDuration,
            curve: TvosTheme.focusCurve,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              boxShadow: _focused || widget.restShadow
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: _focused ? 0.55 : 0.3),
                        blurRadius: _focused ? 40 : 18,
                        offset: Offset(0, _focused ? 22 : 10),
                      ),
                    ]
                  : null,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Leans the focused card toward the thumb and slides a soft glare over it.
class _Tilt extends StatelessWidget {
  final bool active;
  final double radius;
  final Widget child;

  const _Tilt({required this.active, required this.radius, required this.child});

  static const _maxAngle = 5 * math.pi / 180;

  @override
  Widget build(BuildContext context) {
    if (!active) return child;
    return ValueListenableBuilder<Offset>(
      valueListenable: TvosRemote.instance.touch,
      child: child,
      builder: (context, touch, child) => TweenAnimationBuilder<Offset>(
        tween: Tween(end: touch),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        child: child,
        builder: (context, t, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0008)
            ..rotateX(-t.dy * _maxAngle)
            ..rotateY(t.dx * _maxAngle),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Stack(fit: StackFit.passthrough, children: [
              child!,
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(-0.4 + t.dx * 0.8, -0.9 + t.dy * 0.6),
                        radius: 1.1,
                        colors: const [Color(0x2EFFFFFF), Color(0x00FFFFFF)],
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

enum TvosButtonShape { pill, rounded, circle }

/// A glass button that turns white with dark contents when focused, the
/// standard tvOS button.
class TvosButton extends StatelessWidget {
  final String? label;
  final IconData? icon;
  final Widget? iconWidget;
  final VoidCallback? onSelect;
  final FocusNode? focusNode;
  final bool autofocus;
  final TvosButtonShape shape;

  /// White even when not focused: the main action of a page.
  final bool prominent;

  /// For circles: its width and height.
  final double size;
  final double fontSize;
  final EdgeInsets? padding;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  const TvosButton({
    super.key,
    this.label,
    this.icon,
    this.iconWidget,
    this.onSelect,
    this.focusNode,
    this.autofocus = false,
    this.shape = TvosButtonShape.pill,
    this.prominent = false,
    this.size = 84,
    this.fontSize = 24,
    this.padding,
    this.onFocusChange,
    this.onKeyEvent,
  });

  @override
  Widget build(BuildContext context) {
    final radius = switch (shape) {
      TvosButtonShape.pill => 999.0,
      TvosButtonShape.rounded => 16.0,
      TvosButtonShape.circle => size / 2,
    };
    return TvosFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      onSelect: onSelect,
      onFocusChange: onFocusChange,
      onKeyEvent: onKeyEvent,
      radius: radius,
      scale: shape == TvosButtonShape.circle ? 1.12 : 1.06,
      builder: (context, focused) {
        final lit = focused || prominent;
        final fg = lit ? TvosTheme.background : Colors.white;
        final content = Row(mainAxisSize: MainAxisSize.min, children: [
          if (iconWidget != null)
            IconTheme(data: IconThemeData(color: fg, size: fontSize * 1.2), child: iconWidget!)
          else if (icon != null)
            Icon(icon, color: fg, size: fontSize * 1.2),
          if ((icon != null || iconWidget != null) && label != null && label!.isNotEmpty) const SizedBox(width: 12),
          if (label != null && label!.isNotEmpty)
            Text(label!, style: TvosTheme.label.copyWith(color: fg, fontSize: fontSize, fontWeight: lit ? FontWeight.w700 : FontWeight.w600)),
        ]);
        return AnimatedContainer(
          duration: TvosTheme.focusDuration,
          curve: TvosTheme.focusCurve,
          width: shape == TvosButtonShape.circle ? size : null,
          height: shape == TvosButtonShape.circle ? size : null,
          alignment: shape == TvosButtonShape.circle ? Alignment.center : null,
          padding: shape == TvosButtonShape.circle
              ? null
              : padding ??
                  (shape == TvosButtonShape.rounded
                      ? const EdgeInsets.symmetric(horizontal: 40, vertical: 22)
                      : const EdgeInsets.symmetric(horizontal: 28, vertical: 16)),
          decoration: BoxDecoration(
            color: lit ? Colors.white : TvosTheme.glass,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: lit ? Colors.white : TvosTheme.glassBorder),
          ),
          child: content,
        );
      },
      // A shadow under glass at rest would look muddy.
      restShadow: false,
    );
  }
}
