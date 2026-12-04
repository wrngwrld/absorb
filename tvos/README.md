# Absorb for Apple TV

The same Flutter app, running on Apple TV with the remote-driven TV interface
from `lib/tv/` (the one Android TV uses).

Flutter has no tvOS target, so this folder holds a hand-built Xcode project
that runs the app on a prebuilt **Flutter engine for tvOS**
([edde746/flutter-plezy](https://github.com/edde746/flutter-plezy), the engine
behind Plezy's Apple TV app). Its version is pinned in `engine.version`, and
the download is checked against `engine.sha256`.

## Build

You need Xcode with the tvOS platform, and [FVM](https://fvm.app)
(`brew install fvm`). The Flutter SDK matching the engine (`engine.version`)
is installed through FVM, so your global Flutter install is left alone.

**Unsigned .ipa** (sign and install it with Sideloadly or your own certificate):

```sh
tvos/scripts/build_ipa.sh        # → build/tvos/Absorb-tvOS-<version>.ipa
```

**Run from Xcode** (simulator or a paired Apple TV):

```sh
fvm install 3.47.1
FLUTTER_ROOT=~/fvm/versions/3.47.1 ~/fvm/versions/3.47.1/bin/flutter pub get
tvos/scripts/fetch_engine.sh     # engine + tvos/Flutter/Generated.xcconfig
open tvos/Runner.xcodeproj       # scheme "Runner"
```

There is no hot reload: every run is a full Xcode build. Simulator builds
always use the debug (JIT) engine; device builds use release (AOT).

To sign with your own team, create `tvos/Flutter/Local.xcconfig` (ignored by
git):

```
DEVELOPMENT_TEAM = ABCDE12345
ABSORB_BUNDLE_ID = com.example.absorb.tv
```

The Top Shelf needs the app group `group.<ABSORB_BUNDLE_ID>` on both targets.

## How it fits together

| Piece | Where |
| --- | --- |
| Xcode project (generated, no CocoaPods) | `scripts/generate_project.rb` → `Runner.xcodeproj`. Rerun after adding or removing a native file. |
| Dart build for the tvOS engine | `scripts/xcode_appletv.sh` (adapted from Plezy), called by the "Build Flutter" and "Embed Flutter" phases. Compiles with `-DTVOS_BUILD=true`. |
| App entry, Siri Remote Play/Pause | `Runner/AppDelegate.swift` |
| Audio playback, Now Playing, remote commands | Shared with the iPhone app: `ios/Runner/Audio/*` (the AVQueuePlayer engine) and `packages/audio_service`, compiled into the TV app by reference. |
| Absorb's other platform channels | `Runner/TvosChannels.swift`. Phone-only ones (widgets, CarPlay, Siri…) answer as no-ops. |
| Flutter plugins | `Runner/Plugins/`: copies of the pub.dev plugins Absorb needs, with tvOS guards. tvOS gets no generated plugin registrant, so they are registered in `AppDelegate.swift` (and SharedPreferences in `lib/tvos/tvos_app.dart`). |
| Top Shelf | `TopShelfExtension/`, fed by `Runner/TopShelfPlugin.swift` from `lib/tvos/tvos_app.dart` |
| Icons | `scripts/make_icons.swift` renders the layered icon and Top Shelf images from `assets/icon/`. |

On the Dart side `AppPlatform.isTvos` (`lib/utils/app_platform.dart`) is the
switch. `dart:io` reports tvOS as iOS, so `isIOS` stays true; that keeps the
iPhone's native audio engine. `lacksPhoneExtras` turns off what the TV has no
native side for.

### Siri Remote

- Clicks on the ring and clickpad arrive as arrow and select keys from the engine.
- Swipes on the touch surface become focus steps (`lib/tvos/tvos_remote.dart`).
- Play/Pause plays or pauses.
- Menu is Back inside the app. From Home, with the player closed, it goes to
  the Apple TV home screen and audio keeps playing.

## The Apple TV screens

On Apple TV the signed-in app runs on its own screens in `lib/tvos/ui/`, made to look like the
Apple TV and Music apps. Android TV keeps `lib/tv/`; `lib/main.dart` picks `TvosShell` on tvOS.

| Screen | Where |
| --- | --- |
| Look: colours, SF type, tvOS insets | `tvos_theme.dart` |
| Blurred cover backdrop behind each page | `tvos_backdrop.dart` |
| Focus: lift, shadow, tilt and glare toward the thumb (`TvosFocusable`), glass buttons (`TvosButton`) | `tvos_focus.dart` |
| Cover cards, progress bars, item info, frosted menus (`showTvosChoice`) | `tvos_common.dart` |
| Floating tab bar that hides on scroll, Now Playing and library pills; Menu goes page → bar → Home → Apple TV home screen | `tvos_shell.dart` |
| Home: the focused book as a hero, above Continue Listening and the server's shelves | `home/tvos_home.dart` |
| Library: books (paged, sortable), series, authors, lists | `library/tvos_library.dart` |
| Book and podcast pages, and the series, author and list grids | `book/tvos_book_page.dart` |
| Search | `search/tvos_search.dart` |
| Settings: accounts, skip lengths, speed, rewind, sleep timer, night mode | `settings/tvos_settings.dart` |
| Sign-in: QR pairing and typed sign-in | `signin/tvos_signin.dart` |
| Now Playing: chapters, scrubber (swipe to scrub), transport, speed, sleep timer, bookmark | `now_playing/tvos_now_playing.dart` |

Sign-in, the keyboard and the book page reuse the Android TV logic and draw differently on tvOS:
`TvPairScreen` and `TvLoginScreen` hand drawing to `signin/tvos_signin.dart`, `tv_keyboard.dart`
draws large frosted keys, and `openTvBook` opens the new book page.

Debug builds start a loopback remote for driving the simulator from a script:
`curl localhost:9779/press/down,down,select` (keys: up, down, left, right, select, menu,
playpause) and `curl localhost:9779/swipe/300` for a horizontal swipe on the touch surface.
See `lib/tvos/tvos_debug_remote.dart`.

Known gaps:
- The Top Shelf deep link has not been checked against the new player.
- The `tv*` strings exist in English only, like every other `tv*` string in the app, so other
  languages show English for them.
- Podcast episodes, bookmarks and the speed and sleep menus were written but not exercised in the
  simulator.

## Not on Apple TV

Downloads and offline play (tvOS only allows a cache that the system may
purge), the ebook reader (no web view on tvOS), single sign-on, CarPlay, Siri,
widgets and casting. Sign in with a username and password, or by pairing
with the Absorb phone app from the QR code.

## Updating

- **Flutter / engine:** bump `engine.version` and `engine.sha256` to a
  flutter-plezy release. Absorb's Flutter version must match it.
- **Plugin copies:** each file in `Runner/Plugins/` says which package
  version it is and what was changed. When `pubspec.lock` moves one of those
  packages, copy the new sources and apply the same changes again.
