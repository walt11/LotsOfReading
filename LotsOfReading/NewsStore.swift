import SwiftUI

@MainActor final class NewsStore: ObservableObject {
    @Published var account: Account?
    @Published var snapshot = Snapshot()
    @Published var syncing = false
    @Published var error: String?
    @Published var demo = false
    @Published var accounts: [Account] = []
    @Published var openedArticleID: Int?
    @Published var incomingFeed: IncomingFeedRequest?
    @Published var incomingFeedError: String?
    @Published var downloadStatus: String?
    var shareImportOwner: String?
    private var downloadTask: Task<Void, Never>?
    private var downloadGeneration = UUID()
    private let cacheBase: URL
    var contextID: String { demo ? "demo" : account?.id ?? "none" }
    private var cache: URL { cacheBase.deletingLastPathComponent().appendingPathComponent(cacheBase.deletingPathExtension().lastPathComponent + "-" + (account?.id ?? "none") + ".json") }
    var generation = UUID()
    let localClient: LocalFeedClient
    private var refreshRequested = false
    private var unreadableCache: URL?
    private let apiFactory: (Account) -> any NewsService
    let usesAccountVault: Bool
    init(restoreAccount: Bool = true, cacheURL: URL? = nil, localClient: LocalFeedClient = LocalFeedClient(), apiFactory: @escaping (Account) -> any NewsService = { NewsAPI(account: $0) }) {
        self.apiFactory = apiFactory
        #if DEBUG
        let testingLocal = ProcessInfo.processInfo.arguments.contains("--local-onboarding-test")
        let testingStoreScreenshots = ProcessInfo.processInfo.arguments.contains("--store-screenshots")
        self.localClient = testingLocal && ProcessInfo.processInfo.arguments.contains("--local-feed-fixtures") ? LocalFeedFixture.client : localClient
        #else
        let testingLocal = false
        let testingStoreScreenshots = false
        self.localClient = localClient
        #endif
        usesAccountVault = restoreAccount && !testingLocal && !testingStoreScreenshots
        cacheBase = cacheURL ?? (testingLocal ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json") : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("news-cache.json"))
        accounts = usesAccountVault ? AccountVault.loadAll() : []
        if usesAccountVault, !accounts.isEmpty { try? AccountVault.saveAll(accounts) }
        account = accounts.first { $0.id == UserDefaults.standard.string(forKey: "activeAccountID") } ?? accounts.first
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--local-onboarding-test") {
            accounts = []; account = nil; return
        }
        if testingStoreScreenshots { startStoreScreenshots(); return }
        if ProcessInfo.processInfo.arguments.contains("--demo") { startDemo(); return }
        #endif
        if account != nil {
            let source = FileManager.default.fileExists(atPath: cache.path) ? cache : cacheBase
            if restoreSnapshot(from: source), persist(), source == cacheBase { try? FileManager.default.removeItem(at: cacheBase) }
        }
    }
    @discardableResult func persist() -> Bool {
        guard !demo, unreadableCache == nil else { return false }
        do {
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: cache, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { self.error = "Could not save offline articles: \(error.localizedDescription)"; return false }
        publishSharedState(); return true
    }
    @discardableResult private func restoreSnapshot(from url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { unreadableCache = nil; return true }
        do { snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url)); unreadableCache = nil; return true }
        catch { unreadableCache = url; self.error = "Could not open this account’s offline library. Its files have been preserved. Unlock your device and retry."; return false }
    }
    func login(server: String, username: String, password: String, service: String = "freshrss") async throws {
        let candidate = try Account.make(server: server, username: username, password: password, service: service)
        let api = NewsAPI(account: candidate)
        let feeds = try await api.feeds()
        var updated = accounts.filter { $0.id != candidate.id }; updated.append(candidate)
        if usesAccountVault { try AccountVault.saveAll(updated) }
        persist(); accounts = updated
        activate(candidate)
        snapshot.feeds = feeds; persist()
        await sync()
    }
    func createLocalAccount() throws {
        let candidate = Account.local
        var updated = accounts
        if !updated.contains(where: { $0.id == candidate.id }) { updated.append(candidate) }
        if usesAccountVault { try AccountVault.saveAll(updated) }
        persist(); accounts = updated; activate(candidate); persist()
    }
    func sync(refresh: Bool = true) async {
        guard !demo, let account else { return }
        if let file = unreadableCache {
            guard restoreSnapshot(from: file) else { return }
            if persist(), file == cacheBase { try? FileManager.default.removeItem(at: file) }
        }
        if account.isLocal { if refresh { await refreshLocalFeeds() }; return }
        refreshRequested = refreshRequested || refresh
        guard !syncing else { return }
        syncing = true
        let token = generation
        defer { if token == generation { syncing = false } }
        do {
            let api = apiFactory(account)
            repeat {
                try Task.checkCancellation()
                // Drain edits added during in-flight writes before downloading server state.
                while !snapshot.pending.isEmpty {
                    let batch = Array(snapshot.pending.prefix(200))
                    try await api.send(batch)
                    guard token == generation else { return }
                    for change in batch {
                        snapshot.pending.removeAll { $0.id == change.id && $0.revision == change.revision && $0.value == change.value }
                    }
                    persist()
                }
                if refreshRequested {
                    refreshRequested = false
                    async let library = api.library()
                    let previousIDs = Set(snapshot.articles.map(\.id))
                    let hadSync = snapshot.lastSync != nil
                    async let articles = api.refreshedArticles(existing: snapshot.articles)
                    let fetched = try await (library, articles)
                    guard token == generation else { return }
                    let removedFeeds = Set(snapshot.feeds.map(\.id)).subtracting(fetched.0.feeds.map(\.id))
                    snapshot.feeds = fetched.0.feeds; snapshot.folders = fetched.0.folders
                    snapshot.articles = fetched.1.filter { !removedFeeds.contains($0.feedId) }
                    for change in snapshot.pending { apply(change) }
                    snapshot.lastSync = Date()
                    if hadSync { await notifyNewArticles(snapshot.articles.filter { !previousIDs.contains($0.id) }) }
                    guard token == generation else { return }
                }
                error = nil
                persist()
            } while !snapshot.pending.isEmpty || refreshRequested
            if refresh { startOfflineDownloads() }
        } catch {
            guard token == generation else { return }
            self.error = error.localizedDescription
        }
    }
    func apply(_ change: Mutation) {
        if let index = snapshot.articles.firstIndex(where: { $0.id == change.articleId }) {
            if change.kind == .read { snapshot.articles[index].unread = !change.value } else { snapshot.articles[index].starred = change.value }
        }
        if let index = snapshot.local?.savedArticles.firstIndex(where: { $0.id == change.articleId }) {
            if change.kind == .read { snapshot.local?.savedArticles[index].unread = !change.value } else { snapshot.local?.savedArticles[index].starred = change.value }
        }
    }
    func change(_ article: Article, kind: Mutation.Kind, value: Bool) {
        let mutation = Mutation(articleId: article.id, kind: kind, value: value)
        apply(mutation)
        if !demo && account?.isLocal != true && snapshot.articles.contains(where: { $0.id == article.id }) { snapshot.pending.removeAll { $0.id == mutation.id }; snapshot.pending.append(mutation) }
        persist()
        Task { await sync(refresh: false) }
    }
    func markRead(_ articles: [Article]) { setRead(articles.filter(\.unread), read: true) }
    func markUnread(_ articles: [Article]) { setRead(articles, read: false) }
    private func setRead(_ articles: [Article], read: Bool) {
        let ids = Set(articles.map(\.id))
        guard !ids.isEmpty else { return }
        var updated = snapshot
        for index in updated.articles.indices where ids.contains(updated.articles[index].id) { updated.articles[index].unread = !read }
        if updated.local != nil {
            for index in updated.local!.savedArticles.indices where ids.contains(updated.local!.savedArticles[index].id) { updated.local!.savedArticles[index].unread = !read }
        }
        if !demo && account?.isLocal != true {
            let remoteIDs = ids.intersection(updated.articles.map(\.id))
            updated.pending.removeAll { $0.kind == .read && ids.contains($0.articleId) }
            updated.pending.append(contentsOf: remoteIDs.sorted().map { Mutation(articleId: $0, kind: .read, value: read) })
        }
        snapshot = updated
        persist(); Task { await sync(refresh: false) }
    }
    func updateFeed(_ feed: Feed, title: String) async throws {
        guard let account, !demo else { return }
        if account.isLocal {
            if let index = snapshot.feeds.firstIndex(where: { $0.id == feed.id }) { snapshot.feeds[index].title = title; persist() }
            return
        }
        _ = try await NewsAPI(account: account).request("feeds/\(feed.id)/rename", method: "PUT", body: ["feedTitle": title])
        await sync()
    }
    func addFeed(url: String, folder: Int) async throws {
        guard let account, !demo else { return }
        let token = generation
        let address = try await FeedDiscovery.subscriptionURL(Self.validFeedURL(url), session: localClient.session).absoluteString
        try Task.checkCancellation()
        guard token == generation else { throw CancellationError() }
        if account.isLocal { try await addLocalFeed(url: address, folder: folder); return }
        guard !snapshot.feeds.contains(where: { LocalFeedClient.normalizedURL($0.url ?? "") == LocalFeedClient.normalizedURL(address) }) else { throw LocalFeedError.duplicate }
        _ = try await NewsAPI(account: account).request("feeds", method: "POST", body: ["url": address, "folderId": folder, "folderName": snapshot.folders.first { $0.id == folder }?.name ?? ""])
        await sync()
    }
    nonisolated static func validFeedURL(_ value: String) throws -> String {
        guard let url = FeedAddress.url(value) else { throw NewsError.invalidFeed }
        return url.absoluteString
    }
    func addFolder(name: String) async throws {
        guard let account, !demo else { return }
        if account.isLocal { _ = try localFolder(name); persist(); return }
        _ = try await NewsAPI(account: account).request("folders", method: "POST", body: ["name": name.trimmingCharacters(in: .whitespacesAndNewlines)])
        await sync()
    }
    func activate(_ candidate: Account) {
        stopDownloads()
        generation = UUID(); syncing = false; refreshRequested = false; error = nil
        account = candidate; demo = false; snapshot = Snapshot(); openedArticleID = nil
        if usesAccountVault { UserDefaults.standard.set(candidate.id, forKey: "activeAccountID") }
        unreadableCache = nil
        restoreSnapshot(from: cache)
        publishSharedState()
    }
    func switchAccount(_ candidate: Account) { persist(); activate(candidate); Task { await sync() } }
    func signOut() {
        if demo {
            if let saved = accounts.first { activate(saved) }
            else { demo = false; account = nil; snapshot = Snapshot() }
            return
        }
        let oldCache = cache, oldID = account?.id
        let remaining = accounts.filter { $0.id != oldID }
        do { if usesAccountVault { try AccountVault.saveAll(remaining) } } catch { self.error = error.localizedDescription; return }
        downloadTask?.cancel(); generation = UUID(); syncing = false; refreshRequested = false
        accounts = remaining; account = nil; snapshot = Snapshot(); error = nil; unreadableCache = nil
        try? FileManager.default.removeItem(at: oldCache)
        if let oldID { Task { await OfflineCache.shared.clear(account: oldID) } }
        if let next = remaining.first { activate(next) }
        publishSharedState()
    }
    func startOfflineDownloads(force: Bool = false) {
        guard !demo, force || UserDefaults.standard.bool(forKey: "offlineDownload") else { return }
        guard downloadTask == nil else { return }
        let owner = contextID
        downloadGeneration = UUID(); let operation = downloadGeneration
        let candidates = allArticles.filter { $0.unread || record($0.id).saved || $0.starred }.sorted { $0.date > $1.date }
        downloadTask = Task {
            defer { if contextID == owner && operation == downloadGeneration { downloadTask = nil; downloadStatus = nil } }
            var failures = 0
            for (index, article) in candidates.enumerated() {
                guard !Task.isCancelled, contextID == owner, operation == downloadGeneration else { return }
                downloadStatus = "Downloading \(index + 1) of \(candidates.count)"
                do {
                    try await OfflineCache.shared.prepare(article, account: owner, fullText: options(article.feedId).mode == .fullText || UserDefaults.standard.bool(forKey: "downloadFullText"), wifiOnly: UserDefaults.standard.object(forKey: "wifiOnlyDownloads") as? Bool ?? true, allowHTTPImages: account?.isLocal == true)
                } catch { failures += 1 }
            }
            guard !Task.isCancelled, contextID == owner, operation == downloadGeneration else { return }
            if failures > 0 { error = "\(failures) articles could not be downloaded. Check your connection or Wi-Fi download setting and try again." }
        }
    }
    func finishOfflineDownloads() async { await downloadTask?.value }
    func stopDownloads() { downloadGeneration = UUID(); downloadTask?.cancel(); downloadTask = nil; downloadStatus = nil }
    func startDemo() {
        downloadTask?.cancel()
        generation = UUID(); syncing = false; refreshRequested = false; error = nil
        demo = true
        snapshot = Snapshot(feeds: [Feed(id: 1, title: "Nextcloud Blog", folderId: 1), Feed(id: 2, title: "Technology", folderId: 1)], folders: [Folder(id: 1, name: "Technology")], articles: [
            Article(id: 1, feedId: 1, title: "Your news. Your cloud. Your pace.", body: "<p>Welcome to LotsOfReading. Keep up with your favorite publications in a quiet, focused reader.</p><h2>A home for every feed</h2><p>Browse folders, save stories with a star, and read downloaded articles offline. Read and starred changes are queued until your next successful sync.</p>", url: "https://nextcloud.com", pubDate: Date().timeIntervalSince1970, unread: true, starred: false),
            Article(id: 2, feedId: 2, title: "A little less scrolling, a little more reading", body: "<p>Use the sidebar to switch between all articles, unread stories, starred favorites, and individual subscriptions.</p>", pubDate: Date().addingTimeInterval(-3600).timeIntervalSince1970, unread: true, starred: true)
        ])
    }
}
