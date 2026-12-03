import AVFoundation
import Flutter
import UIKit

/// The Flutter view on Apple TV. Siri Remote's Play/Pause button reaches
/// UIKit as a press, not as a Flutter key event, so it is caught here and
/// handed to Dart (lib/tvos/tvos_remote.dart) over the same touch channel the
/// tvOS engine uses for the remote's touch surface.
@objc class AbsorbFlutterViewController: FlutterViewController {
  private lazy var remoteChannel = FlutterBasicMessageChannel(
    name: "flutter/gamepadtouchevent",
    binaryMessenger: binaryMessenger,
    codec: FlutterJSONMessageCodec.sharedInstance()
  )

  override var canBecomeFirstResponder: Bool { true }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    becomeFirstResponder()
  }

  override func viewWillDisappear(_ animated: Bool) {
    resignFirstResponder()
    super.viewWillDisappear(animated)
  }

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if presses.contains(where: { $0.type == .playPause }) {
      remoteChannel.sendMessage(["type": "play_pause", "source": "presses"])
      return
    }
    super.pressesBegan(presses, with: event)
  }

  override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if presses.contains(where: { $0.type == .playPause }) { return }
    super.pressesEnded(presses, with: event)
  }

  override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if presses.contains(where: { $0.type == .playPause }) { return }
    super.pressesCancelled(presses, with: event)
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Same category, mode and route policy as the iPhone app, so Apple TV
    // treats Absorb as long-form spoken audio (Now Playing, background audio
    // after Home). The engine activates the session when playback starts.
    do {
      try AVAudioSession.sharedInstance().setCategory(
        .playback, mode: .spokenAudio, policy: .longFormAudio)
    } catch {
      NSLog("[AppDelegate] audio session setup failed: %@", error.localizedDescription)
    }
    application.beginReceivingRemoteControlEvents()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // The storyboard scene creates the Flutter engine after launch. No plugin
  // registrant is generated for tvOS, so every native plugin is registered
  // here by hand, against that engine.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry

    func register(_ name: String, _ body: (FlutterPluginRegistrar) -> Void) {
      if let registrar = registry.registrar(forPlugin: name) { body(registrar) }
    }

    // Flutter plugins, compiled from source (tvos/Runner/Plugins and
    // packages/audio_service).
    register("SharedPreferencesPlugin") { SharedPreferencesPlugin.register(with: $0) }
    register("PathProviderPlugin") { PathProviderPlugin.register(with: $0) }
    register("PackageInfoPlusPlugin") { PackageInfoPlusPlugin.register(with: $0) }
    register("DeviceInfoPlusPlugin") { DeviceInfoPlusPlugin.register(with: $0) }
    register("ConnectivityPlusPlugin") { ConnectivityPlusPlugin.register(with: $0) }
    register("AudioSessionPlugin") { AudioSessionPlugin.register(with: $0) }
    register("AudioServicePlugin") { AudioServicePlugin.register(with: $0) }
    register("SqflitePlugin") { SqflitePlugin.register(with: $0) }

    // Absorb's own channels.
    register("AbsorbTvos") { registrar in
      let messenger = registrar.messenger()
      AbsorbAudioBridge.shared.register(with: messenger)
      TvosChannels.shared.register(with: messenger)
      AbsorbAudioEngine.logSink = { TvosChannels.shared.log($0) }
      AbsorbAudioBridge.logSink = { TvosChannels.shared.log($0) }
      AbsorbAudioEQProcessor.setFormatLogger { TvosChannels.shared.log($0) }
    }
    register("TopShelfPlugin") { TopShelfPlugin.register(with: $0) }
  }
}
