import XCTest
@testable import LotsOfReading

final class FeatureTests: XCTestCase {
    func testOPMLRoundTripDeduplicatesAndPreservesFolders() throws {
        let feeds = [Feed(id: 1, title: "News & Culture", folderId: 7, url: "https://example.com/rss?a=1&b=2"), Feed(id: 2, title: "Standalone", url: "https://other.example/rss")]
        let snapshot = Snapshot(feeds: feeds, folders: [Folder(id: 7, name: "Daily <reads>")])
        let result = try OPMLParser.parse(Data(snapshot.opml.utf8))
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.first { $0.title == "News & Culture" }?.folder, "Daily <reads>")
        XCTAssertEqual(result.first { $0.title == "News & Culture" }?.url, feeds[0].url)
        let duplicate = "<opml><body><outline xmlUrl='https://a.com/rss'/><outline xmlUrl='https://a.com/rss'/><outline xmlUrl='file:///etc/passwd'/></body></opml>"
        XCTAssertEqual(try OPMLParser.parse(Data(duplicate.utf8)).count, 1)
        XCTAssertThrowsError(try OPMLParser.parse(Data("<html><body>Not OPML</body></html>".utf8)))
        XCTAssertThrowsError(try OPMLParser.parse(Data("<opml><outline>".utf8)))
    }
    func testReadabilityExtractsOfflineAndSanitizesActiveMarkup() throws {
        let paragraph = "This is a complete news article about local gardens and growing vegetables. Readers enjoy detailed reporting, helpful advice, and stories from their community. "
        let html = "<html><head><title>A gardening story</title></head><body><nav>Menu</nav><article><h1>A gardening story</h1>" + String(repeating: "<p>\(paragraph)</p>", count: 8) + "<img src='/garden.jpg' onerror='alert(1)'><script>secret()</script><iframe src='https://bad.example'></iframe></article></body></html>"
        let result = try ArticleExtractor.extract(html: html, url: URL(string: "https://example.com/story")!)
        XCTAssertTrue(result.html.contains("local gardens"))
        XCTAssertTrue(result.html.contains("https://example.com/garden.jpg"), result.html)
        XCTAssertFalse(result.html.contains("<script")); XCTAssertFalse(result.html.contains("onerror")); XCTAssertFalse(result.html.contains("<iframe"))
        let safe = try ArticleExtractor.sanitize("<p onclick='x'>Hi <a href='javascript:alert(1)'>there</a></p><form>bad</form><img data-src='/lazy.png'>", url: URL(string: "https://example.com/story"))
        XCTAssertFalse(safe.contains("onclick")); XCTAssertFalse(safe.contains("javascript:")); XCTAssertFalse(safe.contains("<form")); XCTAssertTrue(safe.contains("https://example.com/lazy.png"), safe)
    }
    func testDiscoveryResolvesLinksAndRejectsCredentialURLs() {
        let html = "<link title='Main news' type='application/rss+xml' rel='alternate' href='/rss?a=1&amp;b=2'><link type='application/atom+xml' href='https://user:pass@example.com/feed'>"
        let result = FeedDiscovery.parse(html, base: URL(string: "https://example.com/news")!)
        XCTAssertEqual(result.count, 1); XCTAssertEqual(result[0].title, "Main news"); XCTAssertEqual(result[0].url.absoluteString, "https://example.com/rss?a=1&b=2")
        XCTAssertEqual(FeedDiscovery.parse("<rss version='2.0'><channel/></rss>", base: URL(string: "https://example.com/rss")!).count, 1)
    }
    func testSavedSearchRulesAndDuplicateKeys() {
        let article = Article(id: 1, feedId: 7, title: "Garden news", body: "Fresh vegetables", url: "http://example.com/story?utm_source=rss&a=1#comments", author: "Alice", pubDate: Date().timeIntervalSince1970, unread: true, starred: false)
        let search = SavedSearch(name: "Gardens", query: "garden vegetables", unreadOnly: true, days: 2, maxMinutes: 5, feedID: 7, tag: "Home")
        var record = ReadingRecord(); record.tags = ["home"]
        XCTAssertTrue(search.matches(article, record: record))
        record.tags = []; XCTAssertFalse(search.matches(article, record: record))
        XCTAssertTrue(MuteRule(phrase: "alice", field: .author).matches(article))
        XCTAssertFalse(MuteRule(phrase: "alice", field: .author, feedID: 9).matches(article))
        XCTAssertEqual(article.duplicateKey, "https://example.com/story?a=1")
    }
    func testOldSnapshotStillDecodes() throws {
        let json = #"{"feeds":[],"folders":[],"articles":[],"pending":[]}"#
        XCTAssertNil(try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)).local)
    }
    func testLegacyReadingRecordPreservesSavedStateAndTags() throws {
        let json = #"{"lastOpened":800000000,"progress":0.65,"saved":true,"tags":["Research"],"annotations":[{"id":"08615C55-4223-4535-B0AD-3684FD7B3BBC","quote":"A passage","note":"Remember this","created":800000000}]}"#
        let record = try JSONDecoder().decode(ReadingRecord.self, from: Data(json.utf8))
        XCTAssertEqual(record.lastOpened, Date(timeIntervalSinceReferenceDate: 800000000))
        XCTAssertEqual(record.progress, 0.65)
        XCTAssertTrue(record.saved)
        XCTAssertEqual(record.tags, ["Research"])
        let restored = try JSONDecoder().decode(ReadingRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(restored.lastOpened, record.lastOpened)
        XCTAssertEqual(restored.progress, record.progress)
        XCTAssertEqual(restored.saved, record.saved)
        XCTAssertEqual(restored.tags, record.tags)
    }
    @MainActor func testAccountsKeepReadingStateAndPendingEditsIsolated() throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let store = NewsStore(restoreAccount: false, cacheURL: cache)
        let a = try Account.make(server: "https://one.example", username: "reader", password: "secret")
        let b = try Account.make(server: "https://two.example", username: "reader", password: "secret")
        XCTAssertNotEqual(a.id, b.id)
        store.activate(a)
        let article = Article(id: 1, feedId: 1, title: "A story", unread: true, starred: false)
        store.snapshot.articles = [article]
        store.snapshot.pending = [Mutation(articleId: 1, kind: .read, value: true)]
        store.toggleSaved(article)
        store.saveProgress(article.id, progress: 0.65)
        store.editLocal { $0.records[article.id]?.tags = ["Research"] }
        store.activate(b)
        XCTAssertTrue(store.snapshot.pending.isEmpty); XCTAssertTrue(store.local.records.isEmpty)
        store.editLocal { $0.notificationKeywords = "Second account" }
        store.activate(a)
        XCTAssertEqual(store.snapshot.pending.count, 1)
        XCTAssertTrue(store.record(1).saved)
        XCTAssertEqual(store.record(1).progress, 0.65)
        XCTAssertEqual(store.record(1).tags, ["Research"])
        XCTAssertEqual(store.local.notificationKeywords, "")
    }
    @MainActor func testSavedLocalArticleNeverQueuesServerWrites() {
        let store = NewsStore(restoreAccount: false)
        let article = Article(id: -1, feedId: -1, title: "Saved page", unread: true, starred: false)
        store.editLocal { $0.savedArticles = [article] }
        store.change(article, kind: .read, value: true)
        XCTAssertFalse(store.allArticles[0].unread)
        XCTAssertTrue(store.snapshot.pending.isEmpty)
        store.markUnread([article]); XCTAssertTrue(store.allArticles[0].unread)
        XCTAssertTrue(store.snapshot.pending.isEmpty)
    }
    @MainActor func testUnreadableAccountCacheIsNotOverwritten() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let account = try Account.make(server: "https://reader.example", username: "reader", password: "secret")
        let file = base.deletingLastPathComponent().appendingPathComponent(base.deletingPathExtension().lastPathComponent + "-" + account.id + ".json")
        let damaged = Data("incomplete file".utf8); try damaged.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = NewsStore(restoreAccount: false, cacheURL: base); store.activate(account)
        XCTAssertNotNil(store.error); XCTAssertFalse(store.persist()); XCTAssertEqual(try Data(contentsOf: file), damaged)
    }
    @MainActor func testDeepLinkForRemovedAccountDoesNotOpenAnotherAccountsArticle() throws {
        let store = NewsStore(restoreAccount: false)
        store.account = try Account.make(server: "https://reader.example", username: "reader", password: "secret")
        store.handleURL(URL(string: "lotsofreading://article/1?account=removed")!)
        XCTAssertNil(store.openedArticleID)
        store.handleURL(URL(string: "lotsofreading://article/1?account=" + store.contextID)!)
        XCTAssertEqual(store.openedArticleID, 1)
    }
    func testOfflineImageURLsResolveToCachedFiles() async throws {
        let account = String(repeating: "a", count: 64), url = URL(string: "https://example.com/image.jpg?a=1&b=2")!
        let file = OfflineCache.assetFile(url, account: account)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: file)
        let html = await OfflineCache.shared.offlineHTML("<img src=\"https://example.com/image.jpg?a=1&amp;b=2\">", account: account)
        XCTAssertTrue(html.contains("lor-image://")); XCTAssertFalse(html.contains("https://"))
        await OfflineCache.shared.clear(account: account)
    }
}
