import 'package:flutter/material.dart';

/// The look of the Apple TV app: dark, the cover's colors blurred behind
/// everything, SF type, and white for whatever the remote is on.
abstract final class TvosTheme {
  /// The canvas when no cover colors it.
  static const background = Color(0xFF06090C);

  /// tvOS's title-safe area at 1920 × 1080 points.
  static const sideInset = 120.0;
  static const topInset = 48.0;

  static const focusScale = 1.08;
  static const focusDuration = Duration(milliseconds: 180);
  static const focusCurve = Curves.easeOutCubic;

  static const glass = Color(0x24FFFFFF);
  static const glassBorder = Color(0x29FFFFFF);
  static const secondary = Color(0xB8FFFFFF);
  static const tertiary = Color(0x8CFFFFFF);

  /// The system font: SF Pro on Apple TV.
  static const _text = 'CupertinoSystemText';
  static const _display = 'CupertinoSystemDisplay';

  static const caption = TextStyle(
    fontFamily: _text,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: 3,
    color: Color(0xA6FFFFFF),
  );
  static const hero = TextStyle(
    fontFamily: _display,
    fontSize: 76,
    height: 1.04,
    fontWeight: FontWeight.w800,
    letterSpacing: -1,
    color: Colors.white,
  );
  static const title = TextStyle(
    fontFamily: _display,
    fontSize: 58,
    height: 1.06,
    fontWeight: FontWeight.w800,
    color: Colors.white,
  );
  static const shelfTitle = TextStyle(
    fontFamily: _display,
    fontSize: 30,
    fontWeight: FontWeight.w700,
    color: Colors.white,
  );
  static const subtitle = TextStyle(fontFamily: _text, fontSize: 29, color: secondary);
  static const body = TextStyle(fontFamily: _text, fontSize: 25, fontWeight: FontWeight.w500, color: Colors.white);
  static const label = TextStyle(fontFamily: _text, fontSize: 24, fontWeight: FontWeight.w600, color: Colors.white);
  static const tileTitle = TextStyle(fontFamily: _text, fontSize: 21, fontWeight: FontWeight.w600, color: Colors.white);
  static const tileSubtitle = TextStyle(fontFamily: _text, fontSize: 19, color: Color(0x99FFFFFF));
  static const small = TextStyle(fontFamily: _text, fontSize: 22, color: Color(0xB3FFFFFF));

  /// The Material theme under the new screens, so stock widgets (dialogs,
  /// progress) match the dark glass look.
  static ThemeData material(ThemeData base) => base.copyWith(
        scaffoldBackgroundColor: background,
        colorScheme: base.colorScheme.copyWith(
          brightness: Brightness.dark,
          primary: Colors.white,
          onPrimary: background,
          surface: background,
          onSurface: Colors.white,
        ),
      );
}
