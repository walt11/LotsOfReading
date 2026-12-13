import XCTest
@testable import LotsOfReading

final class APITests: XCTestCase {
    func testAccountRedirectsKeepCredentialsOnTheirHTTPSOrigin() {
        let origin = URL(string: "https://reader.example/rss")!
        XCTAssertTrue(NewsHTTPTransport.permitsRedirect(from: origin, to: URL(string: "https://reader.example:443/api/")))
        for address in ["http://reader.example/api", "https://different.example/api", "https://reader.example:8443/api", "https://user:pass@reader.example/api"] {
            XCTAssertFalse(NewsHTTPTransport.permitsRedirect(from: origin, to: URL(string: address)))
        }
    }
    func api(service: String = "freshrss") throws -> NewsAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return NewsAPI(account: try Account.make(server: "https://example.com/rss/api/greader.php/", username: "user", password: "a&b=+", service: service), session: URLSession(configuration: configuration))
    }
    override func tearDown() { StubURLProtocol.handler = nil; StubURLProtocol.statusCode = 200; super.tearDown() }
    func testFreshRSSBatchesWritesAndReusesAuthentication() async throws {
        var loginCount = 0, tokenCount = 0, writeBodies: [String] = []
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            XCTAssertFalse(path.contains("greader.php/api/greader.php"))
            if path.hasSuffix("ClientLogin") {
                loginCount += 1
                XCTAssertTrue(Self.body(request).contains("Passwd=a%26b%3D%2B"))
                return "Auth=test-token\n"
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "GoogleLogin auth=test-token")
            if path.hasSuffix("/token") { tokenCount += 1; return "write-token" }
            writeBodies.append(Self.body(request)); return "OK"
        }
        let api = try api()
        try await api.send([Mutation(articleId: 10, kind: .read, value: true), Mutation(articleId: 11, kind: .read, value: true)])
        try await api.send([Mutation(articleId: 12, kind: .star, value: false)])
        XCTAssertEqual(loginCount, 1); XCTAssertEqual(tokenCount, 1)
        XCTAssertEqual(writeBodies.count, 2)
        XCTAssertEqual(writeBodies[0].components(separatedBy: "i=").count - 1, 2)
        XCTAssertTrue(writeBodies[0].contains("000000000000000a"))
        XCTAssertTrue(writeBodies[1].contains("r=user%2F-%2Fstate%2Fcom.google%2Fstarred"))
    }
    func testNextcloudWritesUsePUTAndBulkItemIDs() async throws {
        var paths: [String] = []
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            paths.append(request.url!.lastPathComponent)
            let body = Self.body(request)
            XCTAssertTrue(body.contains(request.url!.path.contains("starred") ? "itemIds" : "items"))
            return ""
        }
        try await api(service: "nextcloud").send([Mutation(articleId: 1, kind: .read, value: true), Mutation(articleId: 2, kind: .star, value: true)])
        XCTAssertEqual(paths, ["multiple", "multiple"])
    }
    func testEmptyFoldersAndStableFolderIDs() async throws {
        StubURLProtocol.handler = { request in
            if request.url!.path.hasSuffix("ClientLogin") { return "Auth=test\n" }
            if request.url!.path.hasSuffix("tag/list") { return #"{"tags":[{"id":"user/-/label/Empty","type":"folder"}]}"# }
            return #"{"subscriptions":[{"id":"feed/7","title":"News","categories":[{"label":"Tech"}],"url":"https://feed.example.com/rss","iconUrl":"https://example.com/rss/f.php?feed=7"}]}"#
        }
        let library = try await api().library()
        XCTAssertEqual(library.folders.count, 2)
        XCTAssertEqual(library.feeds.first?.folderId, FreshAPI.folderID("Tech"))
        XCTAssertEqual(library.feeds.first?.iconURL(relativeTo: nil)?.absoluteString, "https://example.com/rss/f.php?feed=7")
        XCTAssertEqual(library.folders.first { $0.name == "Empty" }?.id, FreshAPI.folderID("Empty"))
    }
    func testPaginationDeduplicatesAndReadsEnclosures() async throws {
        var pages = 0
        StubURLProtocol.handler = { request in
            if request.url!.path.hasSuffix("ClientLogin") { return "Auth=test\n" }
            pages += 1
            let item = #"{"id":"tag:google.com,2005:reader/item/000000000000000a","origin":{"streamId":"feed/7"},"categories":[],"enclosure":[{"href":"https://example.com/audio.mp3","type":"audio/mpeg"}]}"#
            return "{\"items\":[\(item)],\"continuation\":\"\(pages == 1 ? "next" : "")\"}"
        }
        let articles = try await api().articles()
        XCTAssertEqual(pages, 2); XCTAssertEqual(articles.count, 1)
        XCTAssertEqual(articles.first?.id, 10)
        XCTAssertEqual(articles.first?.enclosureMime, "audio/mpeg")
    }
    func testNextcloudPaginationRejectsNonAdvancingPage() async throws {
        var requests = 0
        StubURLProtocol.handler = { request in
            requests += 1
            let items = (1...200).map { "{\"id\":\($0),\"feedId\":1,\"unread\":true,\"starred\":false}" }.joined(separator: ",")
            return "{\"items\":[\(items)]}"
        }
        do { _ = try await api(service: "nextcloud").articles(); XCTFail("Repeated pages must fail") } catch { }
        XCTAssertEqual(requests, 2)
    }
    func testMalformedResponseDoesNotBecomeEmptyLibrary() async throws {
        StubURLProtocol.handler = { request in request.url!.path.hasSuffix("ClientLogin") ? "Auth=test" : "{}" }
        do { _ = try await api().articles(); XCTFail("Must reject missing items") } catch { }
        do { _ = try await api().library(); XCTFail("Must reject missing subscriptions") } catch { }
    }
    func testFreshIncrementalFetchesOnlyMissingBodiesAndReconcilesStates() async throws {
        var fetchedIDs = ""
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path.hasSuffix("ClientLogin") { return "Auth=test" }
            if path.hasSuffix("items/ids") {
                let stream = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "s" }!.value!
                let ids = stream.hasSuffix("reading-list") ? [10, 11] : stream.hasSuffix("unread") ? [11] : [10]
                return "{\"itemRefs\":[" + ids.map { "{\"id\":\"\($0)\"}" }.joined(separator: ",") + "]}"
            }
            XCTAssertTrue(path.hasSuffix("items/contents"))
            fetchedIDs = Self.body(request)
            return #"{"items":[{"id":"tag:google.com,2005:reader/item/000000000000000b","origin":{"streamId":"feed/7"},"categories":[],"title":"New article"}]}"#
        }
        let existing = [Article(id: 10, feedId: 7, title: "Cached body", unread: true, starred: false), Article(id: 9, feedId: 7, title: "Removed", unread: true, starred: false)]
        let result = try await api().refreshedArticles(existing: existing)
        XCTAssertEqual(Set(result.map(\.id)), [10, 11])
        XCTAssertEqual(fetchedIDs, "i=11")
        XCTAssertEqual(result.first { $0.id == 10 }?.unread, false)
        XCTAssertEqual(result.first { $0.id == 10 }?.starred, true)
        XCTAssertEqual(result.first { $0.id == 10 }?.title, "Cached body")
        XCTAssertEqual(result.first { $0.id == 11 }?.unread, true)
    }
    func testNextcloudIncrementalUsesServerModificationCursor() async throws {
        StubURLProtocol.handler = { request in
            XCTAssertTrue(request.url!.path.hasSuffix("items/updated"))
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            XCTAssertEqual(query.first { $0.name == "lastModified" }?.value, "199")
            return #"{"items":[{"id":1,"feedId":2,"unread":false,"starred":true,"lastModified":250}]}"#
        }
        let result = try await api(service: "nextcloud").refreshedArticles(existing: [Article(id: 1, feedId: 2, unread: true, starred: false, lastModified: 200)])
        XCTAssertEqual(result.count, 1); XCTAssertFalse(result[0].unread); XCTAssertTrue(result[0].starred)
    }
    func testFreshFeedAndFolderManagementUsesCorrectOperations() async throws {
        var writes: [(String, String)] = []
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path.hasSuffix("ClientLogin") { return "Auth=test" }
            if path.hasSuffix("/token") { return "token" }
            writes.append((request.url!.lastPathComponent, Self.body(request))); return "OK"
        }
        let api = try api()
        try await api.moveFeed(7, folderID: 0, folderName: "", oldName: "Old")
        try await api.renameFolder(Folder(id: 1, name: "Old"), name: "New")
        try await api.removeFolder(Folder(id: 1, name: "New"))
        try await api.removeFeed(7)
        XCTAssertTrue(writes[0].1.contains("a=user%2F-%2Flabel%2F"))
        XCTAssertEqual(writes[1].0, "rename-tag"); XCTAssertTrue(writes[1].1.contains("dest=user%2F-%2Flabel%2FNew"))
        XCTAssertEqual(writes[2].0, "disable-tag")
        XCTAssertTrue(writes[3].1.contains("ac=unsubscribe"))
    }
    func testFreshRSSSubscribesToNormalizedJSONURLAndPreservesFolder() async throws {
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path.hasSuffix("ClientLogin") { return "Auth=test" }
            if path.hasSuffix("/token") { return "write-token" }
            XCTAssertTrue(path.hasSuffix("subscription/edit"))
            let body = Self.body(request)
            let fields = URLComponents(string: "https://example.com/?" + body)!.queryItems!
            XCTAssertEqual(fields.first { $0.name == "s" }?.value, "feed/https://reederapp.net/AbIl01.json?token=a+b&c")
            XCTAssertEqual(fields.first { $0.name == "a" }?.value, "user/-/label/Reading")
            XCTAssertEqual(fields.first { $0.name == "ac" }?.value, "subscribe")
            return "OK"
        }
        _ = try await api().request("feeds", method: "POST", body: ["url": "feed:https://reederapp.net/\nAbIl01.json?token=a+b&c", "folderName": "Reading"])
    }
    func testFreshRSSJSONSubscriptionFailureGivesSpecificGuidance() async throws {
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path.hasSuffix("ClientLogin") { return "Auth=test" }
            if path.hasSuffix("/token") { return "write-token" }
            StubURLProtocol.statusCode = 400
            return "Bad Request"
        }
        do { _ = try await api().request("feeds", method: "POST", body: ["url": "https://example.com/feed.json"]); XCTFail("Subscription should fail") }
        catch {
            XCTAssertTrue(error.localizedDescription.contains("FreshRSS"))
            XCTAssertTrue(error.localizedDescription.contains("JSON Feed"))
            XCTAssertTrue(error.localizedDescription.contains("HTTP 400"))
        }
    }
    static func body(_ request: URLRequest) -> String {
        if let data = request.httpBody { return String(decoding: data, as: UTF8.self) }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open(); defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable { let count = stream.read(&buffer, maxLength: buffer.count); if count <= 0 { break }; data.append(buffer, count: count) }
        return String(decoding: data, as: UTF8.self)
    }
}
final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> String)?
    static var statusCode = 200
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let text = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.statusCode, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(text.utf8)); client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() { }
}
