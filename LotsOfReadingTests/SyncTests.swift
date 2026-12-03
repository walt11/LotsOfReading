import XCTest
@testable import LotsOfReading

@MainActor final class SyncTests: XCTestCase {
    let article = Article(id: 1, feedId: 1, title: "Story", unread: true, starred: false)
    func store(_ api: MockService) throws -> NewsStore {
        let result = NewsStore(restoreAccount: false, cacheURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), apiFactory: { _ in api })
        result.account = try Account.make(server: "https://example.com", username: "user", password: "secret")
        result.snapshot.articles = [article]
        api.items = [article]
        return result
    }
    func testEditsDuringRefreshAreAppliedAndSentBeforeSyncFinishes() async throws {
        let api = MockService(), started = expectation(description: "fetch started")
        let store = try store(api)
        api.onFetch = { started.fulfill(); await withCheckedContinuation { api.gate = $0 } }
        let sync = Task { await store.sync() }
        await fulfillment(of: [started], timeout: 2)
        store.change(article, kind: .star, value: true)
        api.gate?.resume(); api.gate = nil
        await sync.value
        XCTAssertTrue(store.snapshot.pending.isEmpty)
        XCTAssertTrue(store.snapshot.articles[0].starred)
        XCTAssertEqual(api.sent.flatMap { $0 }.count, 1)
        XCTAssertEqual(api.fetches, 1)
    }
    func testNewerSameValueEditIsNotLostDuringWrite() async throws {
        let api = MockService(), started = expectation(description: "write started")
        let store = try store(api)
        api.onSend = {
            if api.sent.count == 1 { started.fulfill(); await withCheckedContinuation { api.gate = $0 } }
        }
        store.snapshot.pending = [Mutation(articleId: 1, kind: .read, value: true)]
        let sync = Task { await store.sync(refresh: false) }
        await fulfillment(of: [started], timeout: 2)
        store.change(article, kind: .read, value: false)
        store.change(article, kind: .read, value: true)
        api.gate?.resume(); api.gate = nil
        await sync.value
        XCTAssertEqual(api.sent.count, 2)
        XCTAssertTrue(store.snapshot.pending.isEmpty)
        XCTAssertFalse(store.snapshot.articles[0].unread)
        XCTAssertEqual(api.fetches, 0, "Read changes must not redownload the library")
    }
    func testFailureRetainsPendingChangesAndOldArticles() async throws {
        let api = MockService(), store = try store(api)
        api.failure = URLError(.notConnectedToInternet)
        store.snapshot.pending = [Mutation(articleId: 1, kind: .star, value: true)]
        await store.sync()
        XCTAssertEqual(store.snapshot.pending.count, 1)
        XCTAssertEqual(store.snapshot.articles.count, 1)
        XCTAssertNotNil(store.error)
        XCTAssertFalse(store.syncing)
    }
    func testSignOutIgnoresOldRequestFailure() async throws {
        let api = MockService(), started = expectation(description: "fetch started")
        let store = try store(api)
        api.onFetch = { started.fulfill(); await withCheckedContinuation { api.gate = $0 } }
        let sync = Task { await store.sync() }
        await fulfillment(of: [started], timeout: 2)
        store.signOut()
        api.failure = URLError(.timedOut)
        api.gate?.resume(); api.gate = nil
        await sync.value
        XCTAssertNil(store.account)
        XCTAssertNil(store.error)
        XCTAssertTrue(store.snapshot.articles.isEmpty)
        XCTAssertFalse(store.syncing)
    }
    func testDemoDoesNotQueueRemoteChanges() {
        let store = NewsStore(restoreAccount: false)
        store.startDemo()
        store.markRead(store.snapshot.articles)
        XCTAssertTrue(store.snapshot.pending.isEmpty)
    }
}
@MainActor final class MockService: NewsService {
    var items: [Article] = []
    var sent: [[Mutation]] = []
    var fetches = 0
    var failure: Error?
    var gate: CheckedContinuation<Void, Never>?
    var onFetch: (() async -> Void)?
    var onSend: (() async -> Void)?
    func library() async throws -> (feeds: [Feed], folders: [Folder]) { ([], []) }
    func articles() async throws -> [Article] {
        fetches += 1
        await onFetch?()
        if let failure { throw failure }
        return items
    }
    func send(_ mutations: [Mutation]) async throws {
        sent.append(mutations)
        await onSend?()
        if let failure { throw failure }
    }
}
