import XCTest
@testable import LotsOfReading

final class LocalFeedTests: XCTestCase {
    let base = URL(string: "https://example.com/rss")!
    static let rss = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:media="http://search.yahoo.com/mrss/">
    <channel><title>Local &amp; independent</title><link>https://example.com/news</link>
    <image><url>/icon.png</url></image><item><guid isPermaLink="false">story-one</guid><title>First story</title><link>/story</link><description>Short description</description>
    <content:encoded><![CDATA[<p>The complete story.</p><img src="/photo.jpg">]]></content:encoded><dc:creator>Alice</dc:creator><pubDate>Wed, 02 Dec 2026 12:30:00 GMT</pubDate>
    <media:thumbnail url="/thumb.jpg"/><enclosure url="/episode.mp3" type="audio/mpeg"/></item></channel></rss>
    """
    func parse(_ xml: String, id: Int = 7) throws -> ParsedFeed { try FeedParser.parse(Data(xml.utf8), url: base, feedID: id) }
    override func tearDown() { LocalFeedURLProtocol.handler = nil; super.tearDown() }
    func testRSSPreservesContentMediaAndStableIdentity() throws {
        let feed = try parse(Self.rss), item = try XCTUnwrap(feed.articles.first)
        XCTAssertEqual(feed.title, "Local & independent"); XCTAssertEqual(feed.icon, "https://example.com/icon.png")
        XCTAssertEqual(item.author, "Alice"); XCTAssertEqual(item.url, "https://example.com/story")
        XCTAssertTrue(item.body?.contains("The complete story.") == true)
        XCTAssertTrue(item.body?.contains("https://example.com/photo.jpg") == true)
        XCTAssertEqual(item.thumbnailURL?.absoluteString, "https://example.com/thumb.jpg")
        XCTAssertEqual(item.enclosureLink, "https://example.com/episode.mp3"); XCTAssertEqual(item.enclosureMime, "audio/mpeg")
        XCTAssertEqual(item.date, ISO8601DateFormatter().date(from: "2026-12-02T12:30:00Z"))
        XCTAssertTrue(item.unread); XCTAssertFalse(item.starred)
        XCTAssertEqual(item.id, try parse(Self.rss.replacingOccurrences(of: "First story", with: "Updated title")).articles[0].id)
        XCTAssertNotEqual(item.id, try parse(Self.rss, id: 8).articles[0].id)
    }
    func testAtomXHTMLRelativeURLsFeedAuthorAndDuplicateIDs() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom" xml:base="https://example.com/news/"><title>Atom feed</title><author><name>Editor</name></author><link href="/"/>
        <entry xml:base="stories/"><id>tag:example.com,2026:1</id><title>Atom story</title><updated>2026-12-03T10:20:30.123Z</updated><link rel="self" href="entry.xml"/><link href="one"/><link rel="enclosure" href="episode.mp3" type="audio/mpeg"/>
        <content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>Hello <strong>world</strong>.</p><img src="photo.jpg"/></div></content></entry>
        <entry><id>tag:example.com,2026:1</id><title>Duplicate</title></entry></feed>
        """
        let feed = try parse(xml), item = try XCTUnwrap(feed.articles.first)
        XCTAssertEqual(feed.articles.count, 1); XCTAssertEqual(item.author, "Editor")
        XCTAssertEqual(item.url, "https://example.com/news/stories/one")
        XCTAssertTrue(item.body?.contains("Hello <strong>world</strong>.") == true)
        XCTAssertTrue(item.body?.contains("https://example.com/news/stories/photo.jpg") == true)
        XCTAssertEqual(item.enclosureLink, "https://example.com/news/stories/episode.mp3")
        XCTAssertNotNil(item.pubDate)
        XCTAssertEqual(feed.icon, "https://example.com/favicon.ico")
    }
    func testAtomTextIsEscapedAndRSSOneWorks() throws {
        let atom = try parse("<feed xmlns='http://www.w3.org/2005/Atom'><title>Plain</title><entry><id>one</id><content type='text'>&lt;b&gt;Literal text&lt;/b&gt; &amp; more</content></entry></feed>")
        XCTAssertEqual(atom.articles.first?.body, "<p>&lt;b&gt;Literal text&lt;/b&gt; &amp; more</p>")
        let rdf = try parse("<rdf:RDF xmlns:rdf='http://www.w3.org/1999/02/22-rdf-syntax-ns#' xmlns='http://purl.org/rss/1.0/'><channel rdf:about='https://example.com/rss'><title>RSS one</title></channel><item rdf:about='https://example.com/story'><title>Story</title><link>https://example.com/story</link><description>Hello</description></item></rdf:RDF>")
        XCTAssertEqual(rdf.title, "RSS one"); XCTAssertEqual(rdf.articles.count, 1)
    }
    func testRejectsNonFeedsBrokenXMLAndEntityExpansion() throws {
        for xml in ["<html><body>Not a feed</body></html>", "<rss><channel>", "<!DOCTYPE rss [<!ENTITY x 'expanded'>]><rss><channel><title>&x;</title></channel></rss>", "<!DOCTYPE rss [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><rss><channel><title>&x;</title></channel></rss>"] {
            XCTAssertThrowsError(try parse(xml), xml)
        }
        XCTAssertThrowsError(try parse("<feed>" + String(repeating: "<a>", count: 65) + String(repeating: "</a>", count: 65) + "</feed>"))
        XCTAssertTrue(try parse("<rss><channel><title>Empty but valid</title></channel></rss>").articles.isEmpty)
    }
    func testNamespaceURIsWorkWithDifferentPrefixesAndNestedBase() throws {
        let xml = Self.rss.replacingOccurrences(of: "xmlns:content=", with: "xmlns:c=").replacingOccurrences(of: "content:encoded", with: "c:encoded").replacingOccurrences(of: "xmlns:media=", with: "xmlns:m=").replacingOccurrences(of: "media:thumbnail", with: "m:thumbnail")
        let item = try XCTUnwrap(parse(xml).articles.first)
        XCTAssertTrue(item.body?.contains("The complete story.") == true)
        XCTAssertEqual(item.thumbnailURL?.absoluteString, "https://example.com/thumb.jpg")
        let atom = try parse("<feed xmlns='http://www.w3.org/2005/Atom'><entry><id>one</id><content type='xhtml'><div xmlns='http://www.w3.org/1999/xhtml' xml:base='https://images.example/'><img src='photo.jpg'/></div></content></entry></feed>")
        XCTAssertTrue(atom.articles.first?.body?.contains("https://images.example/photo.jpg") == true)
    }
    func client() -> LocalFeedClient {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [LocalFeedURLProtocol.self]
        return LocalFeedClient(session: URLSession(configuration: config))
    }
    func testConditionalRequestsNeverSendCredentialsAndHandle304() async throws {
        var calls = 0
        LocalFeedURLProtocol.handler = { request in
            calls += 1
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            if calls == 1 { return (200, ["ETag": "\"v1\"", "Last-Modified": "Wed, 02 Dec 2026 12:30:00 GMT"], Self.rss) }
            XCTAssertEqual(request.value(forHTTPHeaderField: "If-None-Match"), "\"v1\"")
            XCTAssertEqual(request.value(forHTTPHeaderField: "If-Modified-Since"), "Wed, 02 Dec 2026 12:30:00 GMT")
            return (304, [:], "")
        }
        let client = client(), feed = Feed(id: 7, title: "Feed", url: base.absoluteString)
        let first = try await client.fetch(feed, state: nil), next = try await client.fetch(feed, state: first.state)
        XCTAssertEqual(first.feed?.articles.count, 1); XCTAssertNil(next.feed)
        XCTAssertNotNil(next.state.checked); XCTAssertEqual(next.state.etag, first.state.etag)
    }
    func testHTTPPublisherImagesAndFeedSpecificErrors() async throws {
        let feed = Feed(id: 7, title: "Publisher", faviconLink: "http://example.com/icon.png", url: "http://example.com/feed")
        XCTAssertNil(feed.iconURL(relativeTo: nil))
        XCTAssertEqual(feed.iconURL(relativeTo: nil, allowHTTP: true)?.absoluteString, "http://example.com/icon.png")
        let article = Article(id: 1, feedId: 7, mediaThumbnail: "http://example.com/photo.jpg", unread: true, starred: false)
        XCTAssertEqual(article.thumbnailURL(allowHTTP: true)?.absoluteString, "http://example.com/photo.jpg")
        LocalFeedURLProtocol.handler = { _ in (404, [:], "Missing") }
        do { _ = try await client().fetch(feed, state: nil); XCTFail("HTTP failure should be reported") }
        catch { XCTAssertTrue(error.localizedDescription.contains("feed returned HTTP 404")) }
    }
    @MainActor func store() throws -> NewsStore {
        let store = NewsStore(restoreAccount: false, cacheURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"), localClient: client(), apiFactory: { _ in XCTFail("Local accounts must never use server APIs"); return MockService() })
        try store.createLocalAccount(); return store
    }
    @MainActor func testLocalLibraryRoundTripFolderManagementAndReadState() async throws {
        LocalFeedURLProtocol.handler = { _ in (200, [:], Self.rss) }
        let store = try store()
        XCTAssertTrue(store.account?.isLocal == true); XCTAssertEqual(store.account?.password, "")
        try await store.addFolder(name: "Daily")
        let folder = try XCTUnwrap(store.snapshot.folders.first)
        try await store.addFeed(url: base.absoluteString, folder: folder.id)
        let article = try XCTUnwrap(store.snapshot.articles.first), feed = try XCTUnwrap(store.snapshot.feeds.first)
        store.change(article, kind: .star, value: true); store.markRead([article])
        store.toggleSaved(article); store.saveProgress(article.id, progress: 0.4)
        store.editLocal { $0.records[article.id]?.tags = ["Daily"] }
        XCTAssertTrue(store.snapshot.pending.isEmpty)
        try await store.updateFeed(feed, title: "My custom title")
        await store.sync()
        XCTAssertEqual(store.snapshot.feeds.first?.title, "My custom title")
        XCTAssertFalse(store.snapshot.articles[0].unread); XCTAssertTrue(store.snapshot.articles[0].starred)
        try store.createLocalAccount() // Reusing local account must not reset its library.
        XCTAssertEqual(store.accounts.count, 1); XCTAssertEqual(store.snapshot.articles.count, 1)
        XCTAssertEqual(store.record(article.id).progress, 0.4); XCTAssertTrue(store.record(article.id).saved)
        XCTAssertEqual(store.record(article.id).tags, ["Daily"])
        let opml = try OPMLParser.parse(Data(store.snapshot.opml.utf8))
        XCTAssertEqual(opml.first?.folder, "Daily"); XCTAssertEqual(opml.first?.url, base.absoluteString)
        store.markUnread([article]); XCTAssertTrue(store.snapshot.pending.isEmpty)
        try await store.renameFolder(folder, name: "News")
        XCTAssertEqual(store.snapshot.folders[0].name, "News")
        try await store.deleteFolder(folder)
        XCTAssertNil(store.snapshot.feeds[0].folderId); XCTAssertEqual(store.snapshot.articles.count, 1)
        try await store.deleteFeed(feed); XCTAssertTrue(store.snapshot.articles.isEmpty); XCTAssertTrue(store.snapshot.feeds.isEmpty)
    }
    @MainActor func testPartialFailureAndRollingFeedsPreserveSavedArticles() async throws {
        LocalFeedURLProtocol.handler = { _ in (200, [:], Self.rss) }
        let store = try store()
        try await store.addFeed(url: "https://example.com/one", folder: 0)
        try await store.addFeed(url: "https://example.com/two", folder: 0)
        let original = store.snapshot.articles
        store.markRead(original)
        LocalFeedURLProtocol.handler = { request in
            if request.url?.path == "/one" { throw URLError(.notConnectedToInternet) }
            return (200, [:], Self.rss.replacingOccurrences(of: "story-one", with: "story-two").replacingOccurrences(of: "First story", with: "New story"))
        }
        await store.sync()
        XCTAssertEqual(store.snapshot.articles.count, 3); XCTAssertEqual(store.snapshot.articles.filter(\.unread).count, 1)
        XCTAssertNotNil(store.error)
        let brokenFeed = try XCTUnwrap(store.snapshot.feeds.first { $0.url?.hasSuffix("/one") == true })
        XCTAssertNotNil(store.snapshot.localFeedStates?[brokenFeed.id]?.error)
        LocalFeedURLProtocol.handler = { _ in (304, [:], "") }
        await store.sync(); XCTAssertNil(store.error); XCTAssertEqual(store.snapshot.articles.count, 3)
    }
    @MainActor func testOPMLImportSkipsDuplicatesAndReportsInvalidFeeds() async throws {
        LocalFeedURLProtocol.handler = { request in (200, [:], request.url?.path == "/broken" ? "<html/>" : Self.rss) }
        let store = try store()
        let feeds = [OPMLFeed(title: "One", url: "https://example.com/rss", folder: "Daily"), OPMLFeed(title: "Same", url: "https://EXAMPLE.com:443/rss#section", folder: "Daily"), OPMLFeed(title: "Broken", url: "https://example.com/broken", folder: nil)]
        let failures = await store.importFeeds(feeds) { _, _ in }
        XCTAssertEqual(failures.count, 1); XCTAssertTrue(failures[0].hasPrefix("Broken:"))
        XCTAssertEqual(store.snapshot.feeds.count, 1); XCTAssertEqual(store.snapshot.feeds[0].title, "One")
        XCTAssertEqual(store.snapshot.folders.count, 1)
        do { try await store.addFeed(url: "https://example.com:443/rss", folder: 0); XCTFail("Duplicate must be rejected") } catch { XCTAssertTrue(error is LocalFeedError) }
    }
    @MainActor func testReadEditsDuringDownloadArePreservedAndUnsubscribedFeedsStayRemoved() async throws {
        LocalFeedURLProtocol.handler = { _ in (200, [:], Self.rss) }
        let store = try store()
        try await store.addFeed(url: base.absoluteString, folder: 0)
        let article = store.snapshot.articles[0], feed = store.snapshot.feeds[0]
        let started = expectation(description: "download started"), gate = DispatchSemaphore(value: 0)
        LocalFeedURLProtocol.handler = { _ in
            started.fulfill(); _ = gate.wait(timeout: .now() + 10)
            return (200, [:], Self.rss)
        }
        let task = Task { await store.sync() }
        await fulfillment(of: [started], timeout: 3)
        store.markRead([article]); store.change(article, kind: .star, value: true)
        gate.signal(); await task.value
        XCTAssertFalse(store.snapshot.articles[0].unread); XCTAssertTrue(store.snapshot.articles[0].starred)
        let removing = expectation(description: "second download started")
        LocalFeedURLProtocol.handler = { _ in removing.fulfill(); _ = gate.wait(timeout: .now() + 10); return (200, [:], Self.rss) }
        let second = Task { await store.sync() }
        await fulfillment(of: [removing], timeout: 3)
        try await store.deleteFeed(feed)
        gate.signal(); await second.value
        XCTAssertTrue(store.snapshot.articles.isEmpty); XCTAssertTrue(store.snapshot.feeds.isEmpty)
    }
    @MainActor func testSwitchingAccountIgnoresOldLocalDownload() async throws {
        LocalFeedURLProtocol.handler = { _ in (200, [:], Self.rss) }
        let store = try store()
        try await store.addFeed(url: base.absoluteString, folder: 0)
        let started = expectation(description: "download started"), gate = DispatchSemaphore(value: 0)
        LocalFeedURLProtocol.handler = { _ in started.fulfill(); _ = gate.wait(timeout: .now() + 10); return (200, [:], Self.rss) }
        let task = Task { await store.sync() }
        await fulfillment(of: [started], timeout: 3)
        let remote = try Account.make(server: "https://server.example", username: "reader", password: "secret")
        store.activate(remote)
        gate.signal(); await task.value
        XCTAssertEqual(store.account?.id, remote.id); XCTAssertTrue(store.snapshot.articles.isEmpty); XCTAssertFalse(store.syncing)
        store.activate(.local); XCTAssertEqual(store.snapshot.articles.count, 1)
    }
}

final class LocalFeedURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, [String: String], String))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (status, headers, body) = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() { }
}
