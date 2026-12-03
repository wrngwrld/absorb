import 'dart:io';

import 'package:flutter/foundation.dart';

abstract final class AppPlatform {
  static bool get isWeb => kIsWeb;
  static bool get isAndroid => !kIsWeb && Platform.isAndroid;
  static bool get isIOS => !kIsWeb && Platform.isIOS;
  static bool get isMacOS => !kIsWeb && Platform.isMacOS;
  static bool get isWindows => !kIsWeb && Platform.isWindows;
  static bool get isLinux => !kIsWeb && Platform.isLinux;

  /// Apple TV. The tvOS build (tvos/) compiles with `-DTVOS_BUILD=true`;
  /// dart:io has no tvOS and reports iOS there, so [isIOS] is true as well.
  /// The TV keeps the iPhone's native audio engine and Now Playing, but has
  /// none of the phone's other plugins - see [lacksPhoneExtras].
  static const bool isTvos = bool.fromEnvironment('TVOS_BUILD');

  static bool get isDesktop => isMacOS || isWindows || isLinux;
  static bool get isMobile => isAndroid || isIOS;

  /// A TV driven by a remote: Android TV, Google TV or Apple TV. Set at
  /// startup from the device's features, before the first screen is chosen.
  static bool isTv = isTvos;

  /// The phone's plugins - audio engine, downloads, widgets, car, cast,
  /// notifications - exist on Android and iOS only. The browser and, for now,
  /// the desktop OSes run without them and take the web code paths.
  static bool get lacksPhonePlugins => isWeb || isDesktop;

  /// The iPhone-only extras an Apple TV has no native side for: downloads,
  /// CarPlay, Siri, home screen widgets, quick actions, notifications, app
  /// links, ebooks and the rest of the phone's system integrations.
  static bool get lacksPhoneExtras => lacksPhonePlugins || isTvos;
}
