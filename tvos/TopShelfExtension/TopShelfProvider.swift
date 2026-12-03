import Foundation
import TVServices

/// Shows the books and episodes in progress on the Apple TV home screen when
/// Absorb is in the top row. The app publishes them (TopShelfPlugin.swift)
/// into the shared app group: a JSON list plus the covers as files, so this
/// extension never needs the server or the user's credentials.
final class TopShelfProvider: TVTopShelfContentProvider {
  private struct Payload: Decodable {
    struct Item: Decodable {
      let id: String
      let title: String
      let link: String?
      let cover: String?
      let progress: Double?
    }

    let sectionTitle: String
    let items: [Item]
  }

  override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "AbsorbAppGroup") as? String,
          let data = UserDefaults(suiteName: group)?.data(forKey: "top_shelf"),
          let payload = try? JSONDecoder().decode(Payload.self, from: data),
          !payload.items.isEmpty
    else { return nil }

    let covers = FileManager.default
      .containerURL(forSecurityApplicationGroupIdentifier: group)?
      .appendingPathComponent("TopShelfCovers", isDirectory: true)

    let items: [TVTopShelfSectionedItem] = payload.items.map { entry in
      let item = TVTopShelfSectionedItem(identifier: entry.id)
      item.title = entry.title
      item.imageShape = .square
      if let cover = entry.cover, let covers {
        item.setImageURL(covers.appendingPathComponent(cover), for: [.screenScale1x, .screenScale2x])
      }
      if let progress = entry.progress, progress > 0 {
        item.playbackProgress = min(max(progress, 0), 1)
      }
      if let link = entry.link, let url = URL(string: link) {
        item.playAction = TVTopShelfAction(url: url)
        item.displayAction = TVTopShelfAction(url: url)
      }
      return item
    }

    let section = TVTopShelfItemCollection(items: items)
    section.title = payload.sectionTitle
    return TVTopShelfSectionedContent(sections: [section])
  }
}
