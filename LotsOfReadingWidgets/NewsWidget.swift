import WidgetKit
import SwiftUI
import AppIntents

struct NewsSourceEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "News source")
    static var defaultQuery = NewsSourceQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}
struct NewsSourceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [NewsSourceEntity] { SharedReaderData.read().sources.filter { identifiers.contains($0.id) }.map { NewsSourceEntity(id: $0.id, name: $0.title) } }
    func suggestedEntities() async throws -> [NewsSourceEntity] { SharedReaderData.read().sources.map { NewsSourceEntity(id: $0.id, name: $0.title) } }
    func defaultResult() async -> NewsSourceEntity? { let data = SharedReaderData.read(); return data.sources.first { $0.id == data.activeAccount }.map { NewsSourceEntity(id: $0.id, name: $0.title) } }
}
struct NewsWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "News widget"
    static var description = IntentDescription("Unread headlines from an account, feed, or folder.")
    @Parameter(title: "Source") var source: NewsSourceEntity?
    @Parameter(title: "Unread only", default: true) var unreadOnly: Bool
}
struct NewsEntry: TimelineEntry {
    let date: Date
    var stories: [WidgetStory]
    var title: String
    var count: Int
    var isConfigured: Bool
}
struct NewsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NewsEntry { NewsEntry(date: Date(), stories: [], title: "Unread", count: 12, isConfigured: true) }
    func snapshot(for configuration: NewsWidgetIntent, in context: Context) async -> NewsEntry { entry(configuration) }
    func timeline(for configuration: NewsWidgetIntent, in context: Context) async -> Timeline<NewsEntry> { Timeline(entries: [entry(configuration)], policy: .after(Date().addingTimeInterval(1800))) }
    func entry(_ configuration: NewsWidgetIntent) -> NewsEntry {
        let data = SharedReaderData.read()
        let source = data.sources.first { $0.id == configuration.source?.id } ?? data.sources.first { $0.id == data.activeAccount }
        let stories = data.stories.filter { story in
            story.accountID == (source?.accountID ?? data.activeAccount) && (!configuration.unreadOnly || story.unread)
            && (source?.feedID == nil || story.feedID == source?.feedID)
            && (source?.folderID == nil || story.folderID == source?.folderID)
        }.sorted { $0.date > $1.date }
        let count = configuration.unreadOnly ? source?.unreadCount ?? 0 : source?.totalCount ?? 0
        return NewsEntry(date: Date(), stories: stories, title: source?.title ?? "LotsOfReading", count: count, isConfigured: !data.accounts.isEmpty)
    }
}
struct NewsWidgetView: View {
    let entry: NewsEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Image(systemName: "newspaper"); Text("LOTSOFREADING").font(.caption2.bold()); Spacer(); Text(entry.count.formatted()).font(.headline.monospacedDigit()) }.foregroundStyle(.secondary)
            if !entry.isConfigured { Text("Open LotsOfReading to connect an account.").font(.subheadline) }
            else if entry.stories.isEmpty { Text("All caught up").font(.headline); Text(entry.title).font(.caption).foregroundStyle(.secondary) }
            else { ForEach(entry.stories.prefix(family == .systemSmall ? 1 : family == .systemMedium ? 2 : 5)) { story in
                Link(destination: story.deepLink) { VStack(alignment: .leading, spacing: 3) { Text(story.title).font(.subheadline.weight(.semibold)).lineLimit(family == .systemSmall ? 4 : 2); Text(story.feed).font(.caption2).foregroundStyle(.secondary).lineLimit(1) } }
                if story.id != entry.stories.prefix(family == .systemSmall ? 1 : family == .systemMedium ? 2 : 5).last?.id { Divider() }
            } }
            Spacer(minLength: 0)
        }.containerBackground(.background, for: .widget)
    }
}
@main struct NewsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LotsOfReadingHeadlines", intent: NewsWidgetIntent.self, provider: NewsProvider()) { entry in NewsWidgetView(entry: entry) }
            .configurationDisplayName("Headlines & unread count")
            .description("Keep up with a favorite feed, folder, or account.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
