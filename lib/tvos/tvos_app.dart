import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences_foundation/shared_preferences_foundation.dart';
import 'package:sqflite_darwin/sqflite_darwin.dart';

import '../providers/auth_provider.dart';
import '../providers/library_provider.dart';
import '../services/audio_player_service.dart';
import '../services/chromecast_service.dart';
import '../tv/tv_cover_tile.dart';
import '../tv/tv_home_screen.dart';
import '../utils/absorbing_list.dart';
import '../utils/app_platform.dart';
import 'tvos_debug_remote.dart';
import 'tvos_remote.dart';

/// Apple TV glue. Everything here is a no-op outside the tvOS build.
abstract final class TvosApp {
  /// Before runApp. tvOS gets no generated Dart plugin registrant, so the
  /// plugins it would register on iOS are registered by hand. Not
  /// path_provider: its iOS Dart side is FFI, which tvOS lacks; the default
  /// method channel reaches tvos/Runner/Plugins/path_provider instead.
  static void init() {
    if (!AppPlatform.isTvos) return;
    SharedPreferencesFoundation.registerWith();
    // The image cache (cached_network_image) keeps its index in sqflite.
    SqfliteDarwin.registerWith();
    // A TV has only the remote: focus always shows.
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    TvosRemote.instance.start();
    unawaited(TvosDebugRemote.start());
  }
}

/// The Menu button on the Siri Remote. Inside the app it is Back; on the
/// home screen of the app it must reach tvOS, which then shows the Apple TV
/// home screen (tvOS has no API for an app to leave by itself). The tvOS
/// engine passes Menu on to the system while this is on.
abstract final class TvosMenu {
  /// The tvOS engine delivers Menu as a key, where Android sends the
  /// system's back. Mapped here to what that back does (the root navigator's
  /// maybePop, which PopScope sees), so the TV screens handle it as they do on
  /// Android TV. Null elsewhere: the app's default shortcuts.
  static Map<ShortcutActivator, Intent>? get shortcuts => AppPlatform.isTvos
      ? {
          ...WidgetsApp.defaultShortcuts,
          const SingleActivator(LogicalKeyboardKey.goBack): const _TvosBackIntent(),
          const SingleActivator(LogicalKeyboardKey.escape): const _TvosBackIntent(),
        }
      : null;

  static Map<Type, Action<Intent>>? actions(GlobalKey<NavigatorState> navigator) => AppPlatform.isTvos
      ? {
          ...WidgetsApp.defaultActions,
          _TvosBackIntent: CallbackAction<_TvosBackIntent>(
            onInvoke: (_) => navigator.currentState?.maybePop(),
          ),
        }
      : null;

  static const _channel = BasicMessageChannel<Object?>('flutter/tvos_system_navigation', JSONMessageCodec());
  static bool? _sent;
  static bool? _wanted;
  static bool _sending = false;

  static void passToSystem(bool on) {
    if (!AppPlatform.isTvos) return;
    _wanted = on;
    unawaited(_flush());
  }

  static Future<void> _flush() async {
    if (_sending) return;
    _sending = true;
    try {
      while (_wanted != null && _wanted != _sent) {
        final want = _wanted!;
        try {
          if (await _channel.send({'menuPassthroughEnabled': want}) == true) _sent = want;
        } catch (e) {
          debugPrint('[tvOS] menu passthrough failed: $e');
          return;
        }
        if (_sent != want) return;
      }
    } finally {
      _sending = false;
    }
  }
}

/// The Apple TV Top Shelf: the books and episodes in the Absorbing row,
/// with their covers, shown on the TV's home screen when Absorb sits in the
/// top row. Choosing one opens Absorb straight into its player.
class TvosTopShelf {
  TvosTopShelf._();
  static final instance = TvosTopShelf._();

  static const _channel = MethodChannel('com.absorb.top_shelf');
  static const _maxItems = 12;

  LibraryProvider? _library;
  AuthProvider? _auth;
  Timer? _debounce;
  String? _lastSent;
  bool _mergeLibraries = false;

  /// From the signed-in TV shell, which is where a link can be opened.
  void attach(LibraryProvider library, AuthProvider auth) {
    if (!AppPlatform.isTvos) return;
    detach();
    _library = library;
    _auth = auth;
    library.addListener(_schedule);
    PlayerSettings.getMergeAbsorbingLibraries().then((v) => _mergeLibraries = v);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') _open(call.arguments as String?);
      return true;
    });
    _channel.invokeMethod<String>('getInitialLink').then(_open).catchError((_) {});
    _schedule();
  }

  void detach() {
    _library?.removeListener(_schedule);
    _library = null;
    _debounce?.cancel();
  }

  /// Signed out: nothing of the account stays on the home screen.
  void clear() {
    if (!AppPlatform.isTvos) return;
    _lastSent = null;
    _channel.invokeMethod('setItems', {'items': <Object>[]}).catchError((_) {});
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), _publish);
  }

  Future<void> _publish() async {
    final lib = _library;
    final api = _auth?.apiService;
    if (lib == null || api == null) return;
    final books = buildAbsorbingList(
      lib,
      player: AudioPlayerService(),
      cast: ChromecastService(),
      mergeLibraries: _mergeLibraries,
    );
    final items = <Map<String, Object?>>[];
    for (final book in books.take(_maxItems)) {
      final id = book['id'] as String?;
      if (id == null) continue;
      final episode = (book['recentEpisode'] as Map?)?.cast<String, dynamic>();
      final episodeId = episode?['id'] as String?;
      final progress = episodeId == null ? lib.getProgressData(id) : lib.getEpisodeProgressData(id, episodeId);
      final names = tvItemNames(book);
      items.add({
        'id': absorbingKeyOf(book),
        'title': (episode?['title'] as String?) ?? names.title,
        'coverUrl': lib.getCoverUrl(id, width: 600),
        'progress': (progress?['progress'] as num?)?.toDouble(),
        'link': episodeId == null ? 'absorb://play/$id' : 'absorb://play/$id/$episodeId',
      });
    }
    final signature = items.toString();
    if (signature == _lastSent) return;
    _lastSent = signature;
    try {
      await _channel.invokeMethod('setItems', {
        'items': items,
        'headers': api.mediaHeaders,
        'sectionTitle': 'Continue Listening',
      });
    } catch (e) {
      debugPrint('[tvOS] top shelf publish failed: $e');
    }
  }

  /// absorb://play/<itemId>[/<episodeId>] from a Top Shelf item.
  void _open(String? link) {
    if (link == null) return;
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host != 'play' || uri.pathSegments.isEmpty) return;
    final itemId = uri.pathSegments[0];
    final episodeId = uri.pathSegments.length > 1 ? uri.pathSegments[1] : null;
    final lib = _library;
    final key = episodeId == null ? itemId : '$itemId-$episodeId';
    final item = lib?.absorbingItemCache[key] ?? lib?.absorbingItemCache[itemId];
    if (item == null) return;
    final episode = episodeId == null
        ? null
        : ((item['recentEpisode'] as Map?)?.cast<String, dynamic>() ?? {'id': episodeId});
    tvPlayerRequest.value = TvPlayRequest(item, episode: episode);
  }
}

/// Marks a screen that may hand the Menu button to tvOS: while [atRoot] is
/// true and nothing is pushed over it, Menu leaves for the Apple TV home
/// screen (audio keeps playing); otherwise Menu is Back inside the app.
class TvosMenuRoot extends StatelessWidget {
  final bool atRoot;
  final Widget child;

  const TvosMenuRoot({super.key, required this.atRoot, required this.child});

  @override
  Widget build(BuildContext context) {
    if (AppPlatform.isTvos) {
      final pass = atRoot && (ModalRoute.isCurrentOf(context) ?? true);
      WidgetsBinding.instance.addPostFrameCallback((_) => TvosMenu.passToSystem(pass));
    }
    return child;
  }
}

class _TvosBackIntent extends Intent {
  const _TvosBackIntent();
}
