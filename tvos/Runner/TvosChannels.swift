import AVFoundation
import Flutter
import MediaPlayer
import UIKit

/// The Absorb platform channels that are not plugins, as the Apple TV
/// answers them. The iPhone app answers them in ios/Runner/AppDelegate.swift;
/// here only what makes sense on a TV is real. Channels for features the TV
/// does not have (home screen widget, CarPlay, Siri, the phone's tab bar)
/// answer null, so a stray call from shared Dart code is a quiet no-op
/// rather than a MissingPluginException.
final class TvosChannels: NSObject {
  static let shared = TvosChannels()

  private var channels: [FlutterMethodChannel] = []
  private var backgroundTasks: [Int: UIBackgroundTaskIdentifier] = [:]

  func log(_ line: String) {
    NSLog("%@", line)
  }

  func register(with messenger: FlutterBinaryMessenger) {
    add("com.absorb.equalizer", messenger, handleEqualizer)
    add("com.absorb.screen_wake", messenger, handleScreenWake)
    add("com.absorb.storage", messenger, handleStorage)
    add("com.absorb.time_zone", messenger, handleTimeZone)
    add("com.barnabas.absorb/background", messenger, handleBackground)
    add("com.absorb.audio_output", messenger, handleAudioOutput)
    add("com.absorb.player_core", messenger) { _, result in result(true) }

    // Phone-only features: accepted and ignored.
    for name in [
      "com.absorb.widget",
      "home_widget",
      "com.absorb.carplay",
      "com.absorb.siri",
      "com.absorb.native_tabs",
      "com.absorb.queue_advancer",
      "com.absorb.volume_keys",
      "com.barnabas.absorb/app_icon",
      "com.barnabas.absorb/media_controls",
      "com.barnabas.absorb/tv_pip",
    ] {
      add(name, messenger) { _, result in result(nil) }
    }
  }

  private func add(
    _ name: String,
    _ messenger: FlutterBinaryMessenger,
    _ handler: @escaping (FlutterMethodCall, @escaping FlutterResult) -> Void
  ) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    channel.setMethodCallHandler(handler)
    channels.append(channel)
  }

  // MARK: - Equalizer channel (EQ settings, Now Playing, diagnostics)

  private func handleEqualizer(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let eq = AbsorbAudioEQProcessor.shared
    switch call.method {
    case "init":
      result([
        "bands": 5,
        "frequencies": [60, 230, 910, 3600, 14000],
        "minLevel": -15.0,
        "maxLevel": 15.0,
      ] as [String: Any])
    case "attachSession", "setVirtualizer":
      result(true)
    case "setEnabled":
      eq.setEnabled(args?["enabled"] as? Bool ?? false)
      result(true)
    case "setBand":
      eq.setBandLevel(Int32(args?["level"] as? Int ?? 0), forBand: Int32(args?["band"] as? Int ?? 0))
      result(true)
    case "setBassBoost":
      eq.setBassBoostStrength(Int32(args?["strength"] as? Int ?? 0))
      result(true)
    case "setLoudness":
      eq.setLoudnessGain(Int32(args?["gain"] as? Int ?? 0))
      result(true)
    case "setMono":
      eq.setMonoEnabled(args?["enabled"] as? Bool ?? false)
      result(true)
    case "isBluetoothAudioConnected":
      let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
      result(outputs.contains { $0.portType == .bluetoothA2DP || $0.portType == .bluetoothLE })
    case "getMemoryInfo":
      var info = task_vm_info_data_t()
      var count = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
      let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
      }
      result([
        "footprint": kr == KERN_SUCCESS ? Int64(info.phys_footprint) : -1,
        "available": Int64(os_proc_available_memory()),
      ])
    case "getAudioDiagnostics":
      let session = AVAudioSession.sharedInstance()
      let np = MPNowPlayingInfoCenter.default().nowPlayingInfo
      result([
        "category": session.category.rawValue,
        "mode": session.mode.rawValue,
        "categoryOptions": session.categoryOptions.rawValue,
        "routeSharingPolicy": session.routeSharingPolicy.rawValue,
        "outputVolume": session.outputVolume,
        "isOtherAudioPlaying": session.isOtherAudioPlaying,
        "secondaryAudioShouldBeSilencedHint": session.secondaryAudioShouldBeSilencedHint,
        "outputs": session.currentRoute.outputs.map {
          ["name": $0.portName, "type": $0.portType.rawValue, "uid": $0.uid]
        },
        "inputs": [] as [Any],
        "sampleRate": session.sampleRate,
        "ioBufferDuration": session.ioBufferDuration,
        "nowPlayingHasInfo": np != nil,
        "nowPlayingTitle": np?[MPMediaItemPropertyTitle] as? String ?? "",
        "nowPlayingRate": np?[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? -1,
        "nowPlayingElapsed": np?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double ?? -1,
      ] as [String: Any])
    case "primeNowPlaying":
      // Same merge as the iPhone app: keep the artwork audio_service set when
      // the tile already shows this book.
      let title = args?["title"] as? String ?? ""
      let artist = args?["artist"] as? String ?? ""
      let album = args?["album"] as? String ?? ""
      let duration = args?["duration"] as? Double ?? 0
      let elapsed = args?["elapsed"] as? Double ?? 0
      let existing = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
      let sameBook = !album.isEmpty && (existing[MPMediaItemPropertyAlbumTitle] as? String) == album
      var info: [String: Any] = sameBook ? existing : [:]
      info[MPMediaItemPropertyTitle] = title
      info[MPMediaItemPropertyArtist] = artist
      if !album.isEmpty { info[MPMediaItemPropertyAlbumTitle] = album }
      info[MPNowPlayingInfoPropertyPlaybackRate] = 1.0
      info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
      if duration > 0 {
        info[MPMediaItemPropertyPlaybackDuration] = duration
      } else {
        info.removeValue(forKey: MPMediaItemPropertyPlaybackDuration)
      }
      MPNowPlayingInfoCenter.default().nowPlayingInfo = info
      result(true)
    case "reclaimNowPlaying", "defineWord", "translateText":
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Small system channels

  private func handleScreenWake(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard call.method == "set" else { result(FlutterMethodNotImplemented); return }
    let on = (call.arguments as? [String: Any])?["on"] as? Bool ?? false
    UIApplication.shared.isIdleTimerDisabled = on
    result(true)
  }

  private func handleStorage(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard call.method == "getDeviceStorage" else { result(FlutterMethodNotImplemented); return }
    if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
       let total = (attrs[.systemSize] as? NSNumber)?.int64Value,
       let free = (attrs[.systemFreeSize] as? NSNumber)?.int64Value {
      result(["totalBytes": total, "availableBytes": free])
    } else {
      result(nil)
    }
  }

  private func handleTimeZone(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard call.method == "compare" else { result(FlutterMethodNotImplemented); return }
    let here = TimeZone.current
    var answer: [String: Any] = ["id": here.identifier, "offsetSeconds": here.secondsFromGMT()]
    if let otherId = (call.arguments as? [String: Any])?["other"] as? String,
       let other = TimeZone(identifier: otherId) {
      answer["otherOffsetSeconds"] = other.secondsFromGMT()
    }
    result(answer)
  }

  /// Lets Dart finish a progress sync after the app leaves the foreground.
  private func handleBackground(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "beginWork":
      var id = UIBackgroundTaskIdentifier.invalid
      id = UIApplication.shared.beginBackgroundTask(withName: "absorb.work") { [weak self] in
        self?.endWork(id.rawValue)
      }
      guard id != .invalid else { result(nil); return }
      backgroundTasks[id.rawValue] = id
      result(id.rawValue)
    case "endWork":
      if let raw = call.arguments as? Int { endWork(raw) }
      result(nil)
    default:
      result(nil)
    }
  }

  private func endWork(_ raw: Int) {
    guard let id = backgroundTasks.removeValue(forKey: raw) else { return }
    UIApplication.shared.endBackgroundTask(id)
  }

  private func handleAudioOutput(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "getAudioOutputDevices": result([] as [Any])
    default: result(false)
    }
  }
}
