import SwiftUI
import WidgetKit
import BackgroundTasks
import UserNotifications

extension NewsStore {
    func publishSharedState() {
        guard !demo, usesAccountVault else { return }
        var shared = SharedReaderData.read()
        let accountIDs = Set(accounts.map(\.id))
        shared.stories.removeAll { !accountIDs.contains($0.accountID) || $0.accountID == contextID }
        shared.sources.removeAll { !accountIDs.contains($0.accountID) || $0.accountID == contextID }
        shared.activeAccount = account?.id ?? ""
        shared.accounts = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.isLocal ? $0.displayName : "\($0.displayName) · \($0.detail)") })
        if let account {
            let groups = Dictionary(grouping: snapshot.articles, by: \.feedId)
            let candidates = groups.values.flatMap { articles -> [Article] in
                let sorted = articles.sorted { $0.date > $1.date }
                var ids = Set<Int>()
                return (Array(sorted.prefix(5)) + Array(sorted.filter(\.unread).prefix(5))).filter { ids.insert($0.id).inserted }
            }
            shared.stories += candidates.map { article in
                let feed = snapshot.feeds.first { $0.id == article.feedId }
                return WidgetStory(id: article.id, title: article.headline, feed: feed?.title ?? "Feed", feedID: article.feedId, folderID: feed?.folderId, unread: article.unread, starred: article.starred, date: article.date, accountID: account.id)
            }
            shared.sources.append(WidgetSource(id: account.id, title: "\(account.displayName) · All feeds", accountID: account.id, feedID: nil, folderID: nil, unreadCount: snapshot.articles.filter(\.unread).count, totalCount: snapshot.articles.count))
            shared.sources += snapshot.feeds.map { WidgetSource(id: "\(account.id):feed:\($0.id)", title: $0.title, accountID: account.id, feedID: $0.id, folderID: nil, unreadCount: groups[$0.id]?.filter(\.unread).count ?? 0, totalCount: groups[$0.id]?.count ?? 0) }
            shared.sources += snapshot.folders.map { folder in
                let ids = Set(snapshot.feeds.filter { $0.folderId == folder.id }.map(\.id))
                let articles = snapshot.articles.filter { ids.contains($0.feedId) }
                return WidgetSource(id: "\(account.id):folder:\(folder.id)", title: folder.name, accountID: account.id, feedID: nil, folderID: folder.id, unreadCount: articles.filter(\.unread).count, totalCount: articles.count)
            }
        }
        shared.unreadCount = snapshot.articles.filter(\.unread).count; shared.updated = Date()
        try? SharedReaderData.save(shared)
        WidgetCenter.shared.reloadAllTimelines()
    }
    func notifyNewArticles(_ articles: [Article]) async {
        guard UserDefaults.standard.bool(forKey: "notificationsEnabled"), !demo else { return }
        let owner = contextID
        let keywords = local.notificationKeywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let selected = articles.filter { item in
            item.unread && !local.rules.contains { $0.matches(item) } && (options(item.feedId).notify || keywords.contains { item.matches($0) })
        }
        for article in selected.prefix(10) {
            guard contextID == owner else { return }
            let content = UNMutableNotificationContent()
            content.title = snapshot.feeds.first { $0.id == article.feedId }?.title ?? "LotsOfReading"
            content.body = article.headline; content.sound = .default
            content.userInfo = ["article": article.id, "account": owner]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(owner)-\(article.id)", content: content, trigger: nil))
        }
    }
    func handleURL(_ url: URL) {
        let scheme = url.scheme?.lowercased()
        if scheme == "feed" || (scheme == "lotsofreading" && url.host?.lowercased() == "subscribe") {
            let address: String?
            if scheme == "feed" { address = url.absoluteString }
            else {
                let values = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.filter { $0.name == "url" } ?? []
                address = values.count == 1 ? values.first?.value : nil
            }
            guard let address, let feedURL = FeedAddress.url(address) else {
                incomingFeedError = "This feed link is invalid. Use an HTTP or HTTPS feed address without embedded credentials."
                return
            }
            incomingFeedError = nil
            incomingFeed = IncomingFeedRequest(address: feedURL.absoluteString)
            return
        }
        guard scheme == "lotsofreading", url.host == "article", let id = Int(url.lastPathComponent) else { return }
        incomingFeed = nil
        if let owner = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "account" })?.value, owner != contextID {
            guard let account = accounts.first(where: { $0.id == owner }) else { return }; switchAccount(account)
        }
        openedArticleID = id
    }
    func consumeSharedRequests() async {
        guard !demo, account != nil else { return }
        let owner = contextID
        guard shareImportOwner != owner else { return }; shareImportOwner = owner
        defer { if shareImportOwner == owner { shareImportOwner = nil } }
        for (file, request) in SharedReaderData.requests() where request.accountID == owner {
            do {
                if request.action == "subscribe" {
                    if !snapshot.feeds.contains(where: { $0.url == request.url.absoluteString }) { try await addFeed(url: request.url.absoluteString, folder: 0) }
                } else { try await saveWebpage(request.url, title: request.title) }
                guard owner == contextID else { return }
                try FileManager.default.removeItem(at: file)
            } catch { self.error = "Could not import \(request.title): \(error.localizedDescription)"; return }
        }
    }
    func saveWebpage(_ url: URL, title: String = "") async throws {
        guard WebContent.validURL(url.absoluteString) != nil else { throw ContentError.invalidURL }
        if let existing = allArticles.first(where: { $0.url == url.absoluteString }) {
            if !record(existing.id).saved { toggleSaved(existing) }; return
        }
        let nextID = min(-1, (local.savedArticles.map(\.id).min() ?? 0) - 1)
        var article = Article(id: nextID, feedId: -1, title: title.isEmpty ? url.host : title, body: "<p>Use Full article to download this page for reading.</p>", url: url.absoluteString, pubDate: Date().timeIntervalSince1970, unread: true, starred: false)
        let owner = contextID
        // Save the link before downloading so offline shares are never lost.
        editLocal { value in value.savedArticles.append(article); var record = ReadingRecord(); record.saved = true; value.records[nextID] = record }
        do {
            let result = try await OfflineCache.shared.fullText(article, account: owner)
            guard owner == contextID else { return }
            article.body = result.html; article.title = result.title; article.author = result.author
            editLocal { value in if let index = value.savedArticles.firstIndex(where: { $0.id == nextID }) { value.savedArticles[index] = article } }
        } catch { /* The saved link remains available and can be retried in the reader. */ }
    }
    func moveFeed(_ feed: Feed, folderID: Int, newFolderName: String = "") async throws {
        guard let account, !demo else { return }
        if account.isLocal {
            let id = newFolderName.isEmpty ? folderID : try localFolder(newFolderName)
            guard id == 0 || snapshot.folders.contains(where: { $0.id == id }) else { throw LocalFeedError.invalidFolder }
            if let index = snapshot.feeds.firstIndex(where: { $0.id == feed.id }) { snapshot.feeds[index].folderId = id == 0 ? nil : id; persist() }
            return
        }
        let owner = contextID
        let name = newFolderName.isEmpty ? snapshot.folders.first { $0.id == folderID }?.name ?? "" : newFolderName
        let old = snapshot.folders.first { $0.id == feed.folderId }?.name ?? ""
        try await NewsAPI(account: account).moveFeed(feed.id, folderID: folderID, folderName: name, oldName: old)
        guard owner == contextID else { return }; await sync()
    }
    func deleteFeed(_ feed: Feed) async throws {
        guard let account, !demo else { return }
        if account.isLocal {
            let ids = Set(snapshot.articles.filter { $0.feedId == feed.id }.map(\.id))
            snapshot.articles.removeAll { ids.contains($0.id) }; snapshot.feeds.removeAll { $0.id == feed.id }
            snapshot.localFeedStates?.removeValue(forKey: feed.id)
            if snapshot.local != nil { snapshot.local?.records = local.records.filter { !ids.contains($0.key) }; snapshot.local?.feedOptions.removeValue(forKey: feed.id) }
            persist(); return
        }
        let owner = contextID
        try await NewsAPI(account: account).removeFeed(feed.id)
        guard owner == contextID else { return }
        snapshot.articles.removeAll { $0.feedId == feed.id }; snapshot.feeds.removeAll { $0.id == feed.id }; persist(); await sync()
    }
    func renameFolder(_ folder: Folder, name: String) async throws {
        guard let account, !demo else { return }
        if account.isLocal {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw LocalFeedError.invalidFolder }
            if let index = snapshot.folders.firstIndex(where: { $0.id == folder.id }) { snapshot.folders[index].name = name; persist() }
            return
        }
        let owner = contextID
        try await NewsAPI(account: account).renameFolder(folder, name: name)
        guard owner == contextID else { return }; await sync()
    }
    func deleteFolder(_ folder: Folder) async throws {
        guard let account, !demo else { return }
        if account.isLocal {
            for index in snapshot.feeds.indices where snapshot.feeds[index].folderId == folder.id { snapshot.feeds[index].folderId = nil }
            snapshot.folders.removeAll { $0.id == folder.id }; persist(); return
        }
        let owner = contextID, api = NewsAPI(account: account)
        // Nextcloud deletes contained feeds. Move them out first to preserve subscriptions.
        for feed in snapshot.feeds where feed.folderId == folder.id {
            try await api.moveFeed(feed.id, folderID: 0, folderName: "", oldName: folder.name)
        }
        try await api.removeFolder(folder)
        guard owner == contextID else { return }; await sync()
    }
    func importFeeds(_ feeds: [OPMLFeed], progress: @escaping (Int, Int) -> Void) async -> [String] {
        guard let account, !demo else { return ["Choose an account before importing."] }
        if account.isLocal {
            let token = generation
            var failures: [String] = []
            for (index, feed) in feeds.enumerated() {
                guard token == generation, !Task.isCancelled else { return failures + ["Import stopped."] }
                progress(index + 1, feeds.count)
                if snapshot.feeds.contains(where: { LocalFeedClient.normalizedURL($0.url ?? "") == LocalFeedClient.normalizedURL(feed.url) }) { continue }
                do {
                    let folder = try feed.folder.map { try localFolder($0) } ?? 0
                    try await addLocalFeed(url: feed.url, folder: folder, title: feed.title)
                } catch { failures.append("\(feed.title): \(error.localizedDescription)") }
            }
            if token == generation { persist() }; return failures
        }
        let owner = contextID, api = NewsAPI(account: account)
        var folders = Dictionary(uniqueKeysWithValues: snapshot.folders.map { ($0.name, $0.id) }), failures: [String] = []
        for (index, feed) in feeds.enumerated() {
            guard owner == contextID, !Task.isCancelled else { return failures + ["Import stopped after switching accounts."] }
            progress(index + 1, feeds.count)
            if snapshot.feeds.contains(where: { $0.url == feed.url }) { continue }
            do {
                var folder = feed.folder.flatMap { folders[$0] } ?? 0
                if let name = feed.folder, folder == 0, account.service != "freshrss" {
                    struct Result: Decodable { let folders: [Folder] }
                    let data = try await api.request("folders", method: "POST", body: ["name": name])
                    folder = try JSONDecoder().decode(Result.self, from: data).folders.first?.id ?? 0
                    folders[name] = folder
                }
                _ = try await api.request("feeds", method: "POST", body: ["url": feed.url, "folderId": folder, "folderName": feed.folder ?? ""])
            } catch { failures.append("\(feed.title): \(error.localizedDescription)") }
        }
        if owner == contextID { await sync() }; return failures
    }
}

@MainActor final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static weak var store: NewsStore?
    static let refreshID = "net.jwalter.LotsOfReading.refresh"
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshID, using: nil) { task in
            Task { @MainActor in
                guard let task = task as? BGAppRefreshTask else { return }
                let operation = Task { @MainActor in
                    if let store = Self.store { await store.sync(); await store.finishOfflineDownloads(); task.setTaskCompleted(success: !Task.isCancelled && store.error == nil) }
                    else { task.setTaskCompleted(success: false) }
                    Self.schedule()
                }
                task.expirationHandler = { operation.cancel(); Task { @MainActor in Self.store?.stopDownloads() } }
            }
        }
        return true
    }
    static func schedule() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshID)
        guard UserDefaults.standard.bool(forKey: "backgroundRefresh") else { return }
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date().addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let id = info["article"] as? Int, let account = info["account"] as? String, let url = URL(string: "lotsofreading://article/\(id)?account=\(account)") else { return }
        await MainActor.run { Self.store?.handleURL(url) }
    }
}
