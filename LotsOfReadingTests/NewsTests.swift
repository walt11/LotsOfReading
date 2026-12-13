import XCTest
import SwiftUI
@testable import LotsOfReading

final class NewsTests: XCTestCase {
    func testAccountPreservesSubdirectoryAndRejectsUnsafeURLs() throws {
        let account = try Account.make(server: "https://example.com/nextcloud", username: "john", password: "app-password")
        XCTAssertEqual(account.server.path, "/nextcloud")
        for url in ["http://example.com", "https://user:pass@example.com", "https://example.com?x=y", "not a url"] {
            XCTAssertThrowsError(try Account.make(server: url, username: "john", password: "password"))
        }
    }
    func testFreshRSSAccountAndRelativeThumbnail() throws {
        let account = try Account.make(server: "https://example.com/rss/api/greader.php", username: "reader", password: "api-secret")
        XCTAssertEqual(account.service, "freshrss")
        let article = Article(id: 3, feedId: 1, body: "<img src='/photo.jpg?a=1&amp;b=2'>", url: "https://example.com/story", unread: true, starred: false)
        XCTAssertEqual(article.thumbnailURL?.absoluteString, "https://example.com/photo.jpg?a=1&b=2")
        let old = Data(#"{"server":"https://example.com","username":"reader","password":"secret"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(Account.self, from: old).service)
    }
    func testOPMLPreservesFoldersAndEscapesValues() {
        let snapshot = Snapshot(feeds: [Feed(id: 1, title: "News & Ideas", folderId: 1, url: "https://example.com/feed?a=1&b=2")], folders: [Folder(id: 1, name: "Read <later>")])
        XCTAssertTrue(snapshot.opml.contains("News &amp; Ideas"))
        XCTAssertTrue(snapshot.opml.contains("Read &lt;later&gt;"))
        XCTAssertTrue(snapshot.opml.contains("a=1&amp;b=2"))
        XCTAssertTrue(XMLParser(data: Data(snapshot.opml.utf8)).parse())
    }
    @MainActor func testBulkReadUndoCoalescesQueue() {
        let store = NewsStore(restoreAccount: false, cacheURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)); store.startDemo(); store.demo = false
        let articles = store.snapshot.articles
        store.markRead(articles)
        XCTAssertTrue(store.snapshot.articles.allSatisfy { !$0.unread })
        store.markUnread(articles)
        XCTAssertTrue(store.snapshot.articles.allSatisfy(\.unread))
        XCTAssertEqual(store.snapshot.pending.count, articles.count)
        XCTAssertTrue(store.snapshot.pending.allSatisfy { !$0.value })
    }
    func testLayoutMigrationPreservesExistingPreferences() {
        let name = "LayoutTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        ArticleLayout.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: "articleLayout"), "detailedThumbnail")
        for (compact, images, expected) in [(true, true, "compactThumbnail"), (true, false, "compact"), (false, false, "detailed")] {
            defaults.removeObject(forKey: "articleLayout")
            defaults.set(compact, forKey: "compactList"); defaults.set(images, forKey: "showThumbnails")
            ArticleLayout.migrate(defaults)
            XCTAssertEqual(defaults.string(forKey: "articleLayout"), expected)
        }
        defaults.set("cards", forKey: "articleLayout")
        ArticleLayout.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: "articleLayout"), "cards")
    }
    @MainActor func testAccentColorsPreserveArbitraryRGBAndGrayscale() {
        for hex in ["#007AFF", "#AF52DE", "#194C82", "#000000", "#FFFFFF", "#808080"] {
            XCTAssertEqual(AppAccent.hex(from: AppAccent.color(hex)), hex)
        }
        XCTAssertEqual(AppAccent.hex(from: Color(red: 0.12, green: 0.34, blue: 0.56)), "#1F578F")
        XCTAssertEqual(AppAccent.normalizedHex("  af52de  "), "#AF52DE")
        for invalid in ["", "#123", "#GGGGGG", "#12#3456", "red;display:none"] {
            XCTAssertEqual(AppAccent.normalizedHex(invalid), AppAccent.defaultHex)
        }
    }
    func testUnifiedThemeSelectionAndMigration() {
        XCTAssertEqual(AppTheme.allCases.count, 5)
        let name = "ThemeTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("editorial", forKey: "appDesign")
        AppTheme.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: "appTheme"), "editorial")
        defaults.set("midnight", forKey: "appTheme")
        AppTheme.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: "appTheme"), "midnight")
        XCTAssertEqual(AppTheme.midnight.colorScheme, .dark)
    }
    func testSummaryDecodesEntitiesAndOmitsInactiveContent() {
        XCTAssertEqual("<style>hidden</style><script>secret</script><p>It&#x2019;s &#8212; news &amp; ideas</p>".plainText, "It’s — news & ideas")
        XCTAssertEqual(Article(id: 1, feedId: 1, title: "  ", unread: true, starred: false).headline, "Untitled article")
    }
    func testThumbnailSupportsLazySourcesAndWhitespace() {
        let article = Article(id: 1, feedId: 1, body: "<IMG src = 'data:image/gif;base64,abc' data-src = '/photo.jpg?a=1&amp;b=2'>", url: "https://example.com/story", unread: true, starred: false)
        XCTAssertEqual(article.thumbnailURL?.absoluteString, "https://example.com/photo.jpg?a=1&b=2")
    }
    func testFeedIconsResolveServerPathsAndRejectInvalidLinks() {
        let server = URL(string: "https://reader.example.com/rss/api/greader.php")!
        var feed = Feed(id: 1, title: "News", faviconLink: " /rss/f.php?id=1&amp;v=2 ")
        XCTAssertEqual(feed.iconURL(relativeTo: server)?.absoluteString, "https://reader.example.com/rss/f.php?id=1&v=2")
        feed.faviconLink = "//cdn.example.com/icon.png"
        XCTAssertEqual(feed.iconURL(relativeTo: server)?.absoluteString, "https://cdn.example.com/icon.png")
        for link in ["", "file:///icon.png", "data:image/png;base64,AA", "http://example.com/icon.png", "https://user:password@example.com/icon.png"] {
            feed.faviconLink = link
            XCTAssertNil(feed.iconURL(relativeTo: server))
        }
        feed.faviconLink = nil
        XCTAssertNil(feed.iconURL(relativeTo: server))
    }
    @MainActor func testFeedURLValidation() throws {
        XCTAssertEqual(try NewsStore.validFeedURL(" https://example.com/rss "), "https://example.com/rss")
        XCTAssertEqual(try NewsStore.validFeedURL("feed:https://EXAMPLE.com/\n AbIl01.json?token=a%2Bb%26c#view"), "https://example.com/AbIl01.json?token=a%2Bb%26c")
        XCTAssertEqual(try NewsStore.validFeedURL("FEED://example.com/feed"), "http://example.com/feed")
        for url in ["bad", "file:///etc/passwd", "https://user:pass@example.com/rss", "feed:javascript:alert(1)", "feed:file:///feed", "feed:https://user:pass@example.com/feed", "https://example.com/a b", "https:///missing-host"] { XCTAssertThrowsError(try NewsStore.validFeedURL(url)) }
    }
    func testMutationRoutesMatchAPI() {
        XCTAssertEqual(Mutation(articleId: 42, kind: .read, value: true).route, "items/42/read")
        XCTAssertEqual(Mutation(articleId: 42, kind: .read, value: false).route, "items/42/unread")
        XCTAssertEqual(Mutation(articleId: 42, kind: .star, value: true).route, "items/42/star")
        XCTAssertEqual(Mutation(articleId: 42, kind: .star, value: false).route, "items/42/unstar")
    }
    func testNullArticleContentDecodes() throws {
        let data = Data(#"{"id":1,"feedId":2,"title":null,"body":null,"pubDate":null,"unread":true,"starred":false,"unexpected":"ignored"}"#.utf8)
        let article = try JSONDecoder().decode(Article.self, from: data)
        XCTAssertEqual(article.headline, "Untitled article")
        XCTAssertEqual(article.summary, "")
    }
    func testOfflineQueueRoundTrip() throws {
        var snapshot = Snapshot()
        snapshot.pending = [Mutation(articleId: 9, kind: .star, value: true)]
        let decoded = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded.pending.first?.route, "items/9/star")
    }
    @MainActor func testLocalChangesCoalesce() {
        let store = NewsStore(restoreAccount: false, cacheURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.startDemo(); store.demo = false
        let article = store.snapshot.articles[0]
        store.change(article, kind: .star, value: true)
        store.change(article, kind: .star, value: false)
        XCTAssertEqual(store.snapshot.pending.count, 1)
        XCTAssertFalse(store.snapshot.articles[0].starred)
        XCTAssertEqual(store.snapshot.pending.first?.value, false)
    }
}
