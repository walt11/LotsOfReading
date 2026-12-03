import Foundation

enum SharedReaderData {
    static let group = "group.net.jwalter.LotsOfReading"
    static var root: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }
    static func read() -> WidgetLibrary {
        guard let file = root?.appendingPathComponent("widget-library.json"), let data = try? Data(contentsOf: file), let library = try? JSONDecoder().decode(WidgetLibrary.self, from: data) else { return WidgetLibrary() }
        return library
    }
    static func save(_ library: WidgetLibrary) throws {
        guard let root else { return }
        try JSONEncoder().encode(library).write(to: root.appendingPathComponent("widget-library.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func enqueue(_ request: SharedRequest) throws {
        guard let directory = root?.appendingPathComponent("Inbox") else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(request).write(to: directory.appendingPathComponent(request.id.uuidString + ".json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func requests() -> [(URL, SharedRequest)] {
        guard let root else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Inbox"), includingPropertiesForKeys: nil)) ?? []).compactMap { url in
            guard let data = try? Data(contentsOf: url), let request = try? JSONDecoder().decode(SharedRequest.self, from: data) else { return nil }; return (url, request)
        }.sorted { $0.1.created < $1.1.created }
    }
}
struct WidgetStory: Codable, Identifiable {
    let id: Int
    let title: String
    let feed: String
    let feedID: Int
    let folderID: Int?
    let unread: Bool
    let starred: Bool
    let date: Date
    let accountID: String
    var deepLink: URL { URL(string: "lotsofreading://article/\(id)?account=\(accountID)")! }
}
struct WidgetSource: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let accountID: String
    let feedID: Int?
    let folderID: Int?
    var unreadCount: Int = 0
    var totalCount: Int = 0
}
struct WidgetLibrary: Codable {
    var activeAccount = ""
    var accounts: [String: String] = [:]
    var sources: [WidgetSource] = []
    var stories: [WidgetStory] = []
    var unreadCount = 0
    var updated = Date()
}
struct SharedRequest: Codable, Identifiable {
    var id = UUID()
    var created = Date()
    var accountID: String
    var url: URL
    var title: String
    var action: String // save or subscribe
}
