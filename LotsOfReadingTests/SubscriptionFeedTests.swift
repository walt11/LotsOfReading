import XCTest
@testable import LotsOfReading

final class SubscriptionFeedTests: XCTestCase {
    private let source = URL(string: "https://feeds.example.com/shared.json")!
    private var client: LocalFeedClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LocalFeedURLProtocol.self]
        return LocalFeedClient(session: URLSession(configuration: configuration))
    }
    override func tearDown() { LocalFeedURLProtocol.handler = nil; super.tearDown() }
    @MainActor func testIncomingFeedLinksWaitForAccountAndConfirmation() throws {
        let store = NewsStore(restoreAccount: false, cacheURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"))
        store.handleURL(URL(string: "feed:https://example.com/AbIl01.json?token=a%2Bb")!)
        let request = try XCTUnwrap(store.incomingFeed)
        XCTAssertEqual(request.address, "https://example.com/AbIl01.json?token=a%2Bb")
        XCTAssertNil(store.account); XCTAssertTrue(store.snapshot.feeds.isEmpty)
        try store.createLocalAccount()
        XCTAssertEqual(store.incomingFeed?.id, request.id)
        XCTAssertTrue(store.snapshot.feeds.isEmpty)
        let accountID = store.account?.id
        store.handleURL(URL(string: "lotsofreading://subscribe?url=https%3A%2F%2Fexample.com%2Fsecond.json%3Fx%3Da%26b%3D2")!)
        XCTAssertEqual(store.incomingFeed?.address, "https://example.com/second.json?x=a&b=2")
        XCTAssertEqual(store.account?.id, accountID)
        XCTAssertNotEqual(store.incomingFeed?.id, request.id)
        XCTAssertTrue(store.snapshot.feeds.isEmpty)
        store.handleURL(URL(string: "lotsofreading://article/12")!)
        XCTAssertEqual(store.openedArticleID, 12); XCTAssertNil(store.incomingFeed)
    }
    @MainActor func testInvalidIncomingFeedLinksCannotReplacePendingSubscription() {
        let store = NewsStore(restoreAccount: false)
        store.handleURL(URL(string: "feed:https://example.com/good.json")!)
        let request = store.incomingFeed
        for value in ["feed:file:///private/test", "feed:javascript:alert(1)", "feed:https://name:secret@example.com/feed", "lotsofreading://subscribe", "lotsofreading://subscribe?url=https://a.example&url=https://b.example"] {
            store.handleURL(URL(string: value)!)
            XCTAssertEqual(store.incomingFeed, request)
            XCTAssertNotNil(store.incomingFeedError)
        }
        XCTAssertTrue(store.snapshot.feeds.isEmpty)
    }
    func testAppRegistersFeedAndExistingArticleURLSchemes() {
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        XCTAssertTrue(schemes.contains("feed")); XCTAssertTrue(schemes.contains("lotsofreading"))
    }
    private func document(_ items: [[String: Any]], version: String = "1.1") throws -> Data {
        try JSONSerialization.data(withJSONObject: ["version": "https://jsonfeed.org/version/" + version, "title": "Shared stories", "home_page_url": "https://example.com/", "icon": "https://example.com/icon.png", "authors": [["name": "Feed editor"]], "items": items])
    }
    func testDiscoveryRecognizesReederJSONLinksAndIgnoresUnrelatedJSON() {
        let html = """
        <link type="application/json" rel="alternate" title="Shared stories" href="/AbIl01.json">
        <link type="application/feed+json; charset=utf-8" href="/AbIl01.json">
        <link type="application/json" rel="preload" href="/config.json">
        <link type="application/ld+json" href="/schema.json">
        <link type="application/feed+json" href="https://name:secret@example.com/feed.json">
        """
        let feeds = FeedDiscovery.parse(html, base: URL(string: "https://reederapp.net/AbIl01")!)
        XCTAssertEqual(feeds.count, 1)
        XCTAssertEqual(feeds.first?.title, "Shared stories")
        XCTAssertEqual(feeds.first?.url.absoluteString, "https://reederapp.net/AbIl01.json")
    }
    func testDiscoveryRecognizesDirectJSONFeedButNotArbitraryJSON() throws {
        let json = try document([])
        let result = FeedDiscovery.parse(String(decoding: json, as: UTF8.self), base: source)
        XCTAssertEqual(result.first?.title, "Shared stories")
        XCTAssertEqual(result.first?.url, source)
        for value in ["{}", #"{"title":"Not a feed","items":[]}"#, #"{"version":"https://example.com/1","title":"Invalid","items":[]}"#] {
            XCTAssertTrue(FeedDiscovery.parse(value, base: source).isEmpty)
        }
    }
    func testReederSharingPageResolvesToAdvertisedJSONAndDirectFeedAvoidsProbe() async throws {
        var requests = 0
        LocalFeedURLProtocol.handler = { request in
            requests += 1
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertEqual(request.url?.absoluteString, "https://reederapp.net/AbIl01")
            return (200, ["Content-Type": "text/html"], "<link rel='alternate' type='application/json' href='/AbIl01.json'>")
        }
        let session = client.session
        let result = try await FeedDiscovery.subscriptionURL("feed:https://reederapp.net/\nAbIl01", session: session)
        XCTAssertEqual(result.absoluteString, "https://reederapp.net/AbIl01.json")
        let direct = try await FeedDiscovery.subscriptionURL("feed:" + result.absoluteString, session: session)
        XCTAssertEqual(direct, result)
        let rss = try await FeedDiscovery.subscriptionURL("https://example.com/feed.xml", session: session)
        XCTAssertEqual(rss.absoluteString, "https://example.com/feed.xml")
        XCTAssertEqual(requests, 1)
    }
    func testMissingReederPageReportsUnavailableLink() async throws {
        LocalFeedURLProtocol.handler = { _ in (404, [:], "Not found") }
        do { _ = try await FeedDiscovery.subscriptionURL("https://reederapp.net/missing", session: client.session); XCTFail("Must reject missing shared pages") }
        catch { XCTAssertTrue(error.localizedDescription.contains("no longer available")) }
    }
    func testJSONFeedMapsContentAuthorsDatesImagesAndAttachments() throws {
        let data = try document([["id": "one", "title": "A < B & C", "url": "https://example.com/story", "content_html": "<p>Full story.</p><img src='/photo.jpg'>", "content_text": "Fallback", "authors": [["name": "Alice"], ["name": "Bob"]], "date_published": "2026-12-06T10:20:30.123Z", "image": "https://example.com/thumb.jpg", "attachments": [["url": "https://example.com/video.mp4", "mime_type": "video/mp4"]]]])
        let feed = try FeedParser.parse(data, url: source, feedID: 7)
        let article = try XCTUnwrap(feed.articles.first)
        XCTAssertEqual(feed.title, "Shared stories"); XCTAssertEqual(feed.icon, "https://example.com/icon.png")
        XCTAssertEqual(article.headline, "A < B & C")
        XCTAssertEqual(article.author, "Alice, Bob")
        XCTAssertEqual(article.url, "https://example.com/story")
        XCTAssertTrue(article.body?.contains("https://example.com/photo.jpg") == true)
        XCTAssertFalse(article.body?.contains("Fallback") == true)
        XCTAssertNotNil(article.pubDate)
        XCTAssertEqual(article.thumbnailURL?.absoluteString, "https://example.com/thumb.jpg")
        XCTAssertEqual(article.enclosureMime, "video/mp4")
        XCTAssertTrue(article.unread); XCTAssertFalse(article.starred)
    }
    func testJSONFeedV1EscapesPlainTextAndRejectsUnsafeLinks() throws {
        let data = try document([["id": "one", "content_text": "<script>alert(1)</script>\nSecond line", "url": "javascript:alert(1)", "image": "file:///private/photo", "author": ["name": "Legacy author"], "date_modified": "2026-12-06T10:20:30Z", "attachments": [["url": "https://name:secret@example.com/image.png", "mime_type": "image/png"]]]], version: "1")
        let article = try XCTUnwrap(FeedParser.parse(data, url: source, feedID: 7).articles.first)
        XCTAssertEqual(article.author, "Legacy author")
        XCTAssertEqual(article.body, "<p>&lt;script&gt;alert(1)&lt;/script&gt;<br>Second line</p>")
        XCTAssertNil(article.url); XCTAssertNil(article.mediaThumbnail); XCTAssertNil(article.enclosureLink)
        XCTAssertNotNil(article.pubDate)
    }
    func testJSONFeedIDsRemainStableAndInvalidItemsDoNotDiscardGoodArticles() throws {
        let items: [[String: Any]] = [["id": "one", "content_text": "Original"], ["id": "one", "content_text": "Duplicate"], ["content_text": "Missing identity"], ["id": 3, "content_text": "Wrong identity type"], ["id": "empty"], ["id": "two", "content_text": "Second"]]
        let original = try FeedParser.parse(document(items), url: source, feedID: 7)
        XCTAssertEqual(original.articles.count, 2)
        XCTAssertEqual(original.articles[0].author, "Feed editor")
        let updated = try FeedParser.parse(document([["id": "one", "content_text": "Changed", "title": "New title"]]), url: source, feedID: 7)
        XCTAssertEqual(original.articles[0].id, updated.articles[0].id)
        XCTAssertNotEqual(original.articles[0].id, try FeedParser.parse(document(items), url: source, feedID: 8).articles[0].id)
        XCTAssertTrue(try FeedParser.parse(document([]), url: source, feedID: 7).articles.isEmpty)
        for text in ["{}", #"{"version":"https://jsonfeed.org/version/1.1","title":"Broken","items":null}"#, #"{"version":"https://jsonfeed.org/version/1.1","title":"Broken","items":[7]}"#] {
            XCTAssertThrowsError(try FeedParser.parse(Data(text.utf8), url: source, feedID: 7))
        }
    }
    @MainActor func testLocalJSONSubscriptionRefreshPreservesReadAndStarState() async throws {
        var calls = 0
        let data = try document([["id": "one", "title": "Story", "content_text": "Text"]])
        LocalFeedURLProtocol.handler = { request in
            calls += 1
            XCTAssertEqual(request.url?.absoluteString, "https://feeds.example.com/shared.json")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Accept")?.contains("application/feed+json") == true)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            if calls > 1 { XCTAssertEqual(request.value(forHTTPHeaderField: "If-None-Match"), "v1") }
            return (200, ["Content-Type": "application/json", "ETag": "v1"], String(decoding: data, as: UTF8.self))
        }
        let store = NewsStore(restoreAccount: false, cacheURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"), localClient: client)
        try store.createLocalAccount()
        try await store.addFeed(url: "feed:https://feeds.example.com/\nshared.json", folder: 0)
        let article = try XCTUnwrap(store.snapshot.articles.first)
        store.markRead([article]); store.change(article, kind: .star, value: true)
        await store.sync()
        XCTAssertEqual(store.snapshot.articles.count, 1)
        XCTAssertFalse(store.snapshot.articles[0].unread); XCTAssertTrue(store.snapshot.articles[0].starred)
        XCTAssertEqual(store.snapshot.feeds[0].url, source.absoluteString)
        XCTAssertEqual(calls, 2)
    }
}
