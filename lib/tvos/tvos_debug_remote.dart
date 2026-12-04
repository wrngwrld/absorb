import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../utils/app_platform.dart';
import 'tvos_remote.dart';

/// Debug builds on the tvOS simulator only: a tiny server on the Mac's
/// loopback that presses remote buttons, so the UI can be driven from a
/// script while developing.
///
///   curl localhost:9779/press/down,down,select
///   curl localhost:9779/press/menu
///   curl localhost:9779/press/playpause
abstract final class TvosDebugRemote {
  static const port = 9779;

  static final _keys = {
    'up': (PhysicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowUp),
    'down': (PhysicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowDown),
    'left': (PhysicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowLeft),
    'right': (PhysicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowRight),
    'select': (PhysicalKeyboardKey.enter, LogicalKeyboardKey.enter),
    'menu': (PhysicalKeyboardKey.escape, LogicalKeyboardKey.escape),
  };

  static Future<void> start() async {
    if (!kDebugMode || !AppPlatform.isTvos) return;
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port, shared: true);
      debugPrint('[tvOS] debug remote on http://localhost:$port/press/<keys>');
      server.listen(_serve);
    } catch (e) {
      debugPrint('[tvOS] debug remote unavailable: $e');
    }
  }

  static Future<void> _serve(HttpRequest request) async {
    final parts = request.uri.pathSegments;
    if (parts.length == 2 && parts[0] == 'press') {
      for (final name in parts[1].split(',')) {
        await _press(name.trim());
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      request.response.write('ok\n');
    } else if (parts.length == 2 && parts[0] == 'swipe') {
      // /swipe/<dx>: a horizontal swipe of that many touch points.
      final dx = double.tryParse(parts[1]) ?? 0;
      final remote = TvosRemote.instance;
      remote.handleMessage({'type': 'started', 'x': 500.0, 'y': 500.0});
      for (var i = 1; i <= 10; i++) {
        remote.handleMessage({'type': 'move', 'x': 500.0 + dx * i / 10, 'y': 500.0});
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      remote.handleMessage({'type': 'ended', 'x': 500.0 + dx, 'y': 500.0});
      request.response.write('ok\n');
    } else {
      request.response.statusCode = HttpStatus.notFound;
    }
    await request.response.close();
  }

  static Future<void> _press(String name) async {
    if (name == 'playpause') {
      TvosRemote.instance.handleMessage({'type': 'play_pause'});
      return;
    }
    final key = _keys[name];
    if (key == null) return;
    final manager = ServicesBinding.instance.keyEventManager;
    ui.KeyData data(ui.KeyEventType type) => ui.KeyData(
          timeStamp: Duration(milliseconds: DateTime.now().millisecondsSinceEpoch),
          type: type,
          physical: key.$1.usbHidUsage,
          logical: key.$2.keyId,
          character: null,
          synthesized: true,
        );
    manager.handleKeyData(data(ui.KeyEventType.down));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    manager.handleKeyData(data(ui.KeyEventType.up));
  }
}
