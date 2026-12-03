import Foundation

enum ReaderMode: String, Codable, CaseIterable, Identifiable {
    case feed, fullText, website
    var id: String { rawValue }
    var title: String { switch self { case .feed: return "Feed text"; case .fullText: return "Full article"; case .website: return "Original website" } }
}
struct FeedOptions: Codable {
    var mode: ReaderMode = .feed
    var mustRead = false
    var notify = false
}
struct Annotation: Codable, Identifiable, Hashable {
    var id = UUID()
    var quote = ""
    var note = ""
    var created = Date()
}
struct ReadingRecord: Codable {
    var lastOpened: Date?
    var progress = 0.0
    var saved = false
    var annotations: [Annotation] = []
    var tags: [String] = []
}
struct SavedSearch: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var query = ""
    var unreadOnly = true
    var days = 0
    var maxMinutes = 0
    var feedID: Int?
    var tag = ""
    func matches(_ article: Article, record: ReadingRecord, now: Date = Date()) -> Bool {
        (!unreadOnly || article.unread) && (feedID == nil || feedID == article.feedId)
        && (days == 0 || article.date >= now.addingTimeInterval(-Double(days) * 86400))
        && (maxMinutes == 0 || article.readingMinutes <= maxMinutes)
        && (tag.isEmpty || record.tags.contains { $0.localizedCaseInsensitiveCompare(tag) == .orderedSame })
        && article.matches(query)
    }
}
struct MuteRule: Codable, Identifiable {
    enum Field: String, Codable, CaseIterable { case title, content, author }
    var id = UUID()
    var phrase = ""
    var field: Field = .title
    var feedID: Int?
    var enabled = true
    func matches(_ article: Article) -> Bool {
        guard enabled, !phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, feedID == nil || feedID == article.feedId else { return false }
        let text = field == .title ? article.headline : field == .content ? article.summary : article.author ?? ""
        return text.localizedCaseInsensitiveContains(phrase)
    }
}
struct ReaderLibrary: Codable {
    var feedOptions: [Int: FeedOptions] = [:]
    var records: [Int: ReadingRecord] = [:]
    var savedArticles: [Article] = []
    var searches: [SavedSearch] = []
    var rules: [MuteRule] = []
    var groupDuplicates = false
    var notificationKeywords = ""
}
extension Article {
    var readingMinutes: Int { max(1, Int(ceil(Double(summary.split(whereSeparator: \.isWhitespace).count) / 220))) }
    func matches(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).allSatisfy { term in
            headline.localizedCaseInsensitiveContains(term) || summary.localizedCaseInsensitiveContains(term) || (author ?? "").localizedCaseInsensitiveContains(term)
        }
    }
    var duplicateKey: String {
        guard let url, var components = URLComponents(string: url), components.host != nil else { return "id:\(id)" }
        components.fragment = nil
        components.host = components.host?.lowercased()
        components.scheme = "https"
        components.queryItems = components.queryItems?.filter { !$0.name.lowercased().hasPrefix("utm_") && !["fbclid", "gclid"].contains($0.name.lowercased()) }.sorted { $0.name < $1.name }
        if components.queryItems?.isEmpty == true { components.queryItems = nil }
        return components.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? url
    }
}
extension NewsStore {
    var local: ReaderLibrary { snapshot.local ?? ReaderLibrary() }
    var allArticles: [Article] {
        let ids = Set(snapshot.articles.map(\.id))
        return snapshot.articles + local.savedArticles.filter { !ids.contains($0.id) }
    }
    func editLocal(_ edit: (inout ReaderLibrary) -> Void) {
        var value = local; edit(&value); snapshot.local = value; persist()
    }
    func record(_ id: Int) -> ReadingRecord { local.records[id] ?? ReadingRecord() }
    func options(_ feedID: Int) -> FeedOptions { local.feedOptions[feedID] ?? FeedOptions() }
    func setOptions(_ options: FeedOptions, feedID: Int) { editLocal { $0.feedOptions[feedID] = options } }
    func opened(_ article: Article) {
        editLocal { value in var record = value.records[article.id] ?? ReadingRecord(); record.lastOpened = Date(); value.records[article.id] = record }
    }
    func saveProgress(_ id: Int, progress: Double) {
        guard progress.isFinite else { return }
        editLocal { value in var record = value.records[id] ?? ReadingRecord(); record.progress = min(1, max(0, progress)); value.records[id] = record }
    }
    func toggleSaved(_ article: Article) {
        editLocal { value in
            var record = value.records[article.id] ?? ReadingRecord(); record.saved.toggle(); value.records[article.id] = record
            if record.saved, !value.savedArticles.contains(where: { $0.id == article.id }) { value.savedArticles.append(article) }
        }
    }
    func addAnnotation(_ annotation: Annotation, article: Article) {
        editLocal { value in
            var record = value.records[article.id] ?? ReadingRecord(); record.annotations.append(annotation); value.records[article.id] = record
            if !value.savedArticles.contains(where: { $0.id == article.id }) { value.savedArticles.append(article) }
        }
    }
    var annotationExport: String {
        allArticles.filter { !record($0.id).annotations.isEmpty }.map { article in
            "# \(article.headline)\n\n\(article.url ?? "")\n\n" + record(article.id).annotations.map { note in
                (note.quote.isEmpty ? "" : "> " + note.quote.replacingOccurrences(of: "\n", with: "\n> ") + "\n\n") + note.note
            }.joined(separator: "\n\n")
        }.joined(separator: "\n\n---\n\n")
    }
}
