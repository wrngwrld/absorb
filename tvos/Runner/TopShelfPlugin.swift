import Flutter
import TVServices
import UIKit

/// The app's half of the Top Shelf (tvos/TopShelfExtension).
///
/// Dart publishes the books and episodes in progress with `setItems`. Covers
/// are downloaded here, with the server's auth headers, into the shared app
/// group, so the extension can show them without talking to the server. A
/// Top Shelf item opens `absorb://play/<itemId>[/<episodeId>]`, which reaches
/// Dart through `getInitialLink` (cold launch) or `onLink` (already running).
final class TopShelfPlugin: NSObject, FlutterPlugin {
  static let scheme = "absorb"
  private static var channel: FlutterMethodChannel?
  private static var pendingLink: String?
  private static var dartReady = false

  static var appGroup: String? {
    Bundle.main.object(forInfoDictionaryKey: "AbsorbAppGroup") as? String
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "com.absorb.top_shelf", binaryMessenger: registrar.messenger())
    Self.channel = channel
    let instance = TopShelfPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addSceneDelegate(instance)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "setItems":
      let args = call.arguments as? [String: Any]
      let items = args?["items"] as? [[String: Any]] ?? []
      let headers = args?["headers"] as? [String: String] ?? [:]
      let title = args?["sectionTitle"] as? String ?? "Continue Listening"
      Self.publish(items: items, headers: headers, sectionTitle: title)
      result(true)
    case "getInitialLink":
      Self.dartReady = true
      result(Self.pendingLink)
      Self.pendingLink = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Links

  private static func receive(_ urls: [URL]) -> Bool {
    guard let url = urls.first(where: { $0.scheme?.lowercased() == scheme }) else { return false }
    let link = url.absoluteString
    if dartReady, let channel {
      channel.invokeMethod("onLink", arguments: link)
    } else {
      pendingLink = link
    }
    return true
  }

  // MARK: - Publishing

  private static let queue = DispatchQueue(label: "com.absorb.topshelf")

  private static func publish(items: [[String: Any]], headers: [String: String], sectionTitle: String) {
    queue.async {
      guard let group = appGroup,
            let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
      else {
        NSLog("[TopShelf] app group container unavailable")
        return
      }
      let coversDir = container.appendingPathComponent("TopShelfCovers", isDirectory: true)
      try? FileManager.default.createDirectory(at: coversDir, withIntermediateDirectories: true)

      var stored: [[String: Any]] = []
      var keep: Set<String> = []
      for item in items {
        guard let id = item["id"] as? String, let title = item["title"] as? String else { continue }
        var entry: [String: Any] = ["id": id, "title": title]
        if let link = item["link"] as? String { entry["link"] = link }
        if let progress = item["progress"] as? Double { entry["progress"] = progress }
        let fileName = safeFileName(id) + ".jpg"
        if let coverUrl = (item["coverUrl"] as? String).flatMap(URL.init(string:)) {
          let file = coversDir.appendingPathComponent(fileName)
          if download(coverUrl, headers: headers, to: file) || FileManager.default.fileExists(atPath: file.path) {
            entry["cover"] = fileName
            keep.insert(fileName)
          }
        }
        stored.append(entry)
      }

      // Drop covers of items no longer on the shelf.
      if let existing = try? FileManager.default.contentsOfDirectory(atPath: coversDir.path) {
        for name in existing where !keep.contains(name) {
          try? FileManager.default.removeItem(at: coversDir.appendingPathComponent(name))
        }
      }

      let payload: [String: Any] = ["sectionTitle": sectionTitle, "items": stored]
      if let data = try? JSONSerialization.data(withJSONObject: payload) {
        UserDefaults(suiteName: group)?.set(data, forKey: "top_shelf")
      }
      DispatchQueue.main.async { TVTopShelfContentProvider.topShelfContentDidChange() }
    }
  }

  private static func download(_ url: URL, headers: [String: String], to file: URL) -> Bool {
    var request = URLRequest(url: url, timeoutInterval: 20)
    headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
    let done = DispatchSemaphore(value: 0)
    var ok = false
    URLSession.shared.dataTask(with: request) { data, response, _ in
      defer { done.signal() }
      guard let data, !data.isEmpty,
            (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false
      else { return }
      ok = (try? data.write(to: file, options: .atomic)) != nil
    }.resume()
    done.wait()
    return ok
  }

  private static func safeFileName(_ id: String) -> String {
    String(id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
  }
}

extension TopShelfPlugin: FlutterSceneLifeCycleDelegate {
  // A cold launch brings its link in the connection options;
  // openURLContexts only fires while the scene is connected.
  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let connectionOptions else { return false }
    return Self.receive(connectionOptions.urlContexts.map(\.url))
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    Self.receive(URLContexts.map(\.url))
  }
}
