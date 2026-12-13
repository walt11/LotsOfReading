import Foundation
import Security

/// Publisher feeds may use HTTP; account credentials must stay on their HTTPS origin.
final class NewsHTTPTransport: NSObject, URLSessionTaskDelegate {
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil; configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: NewsHTTPTransport(), delegateQueue: nil)
    }()
    static func permitsRedirect(from original: URL?, to destination: URL?) -> Bool {
        guard let original, let destination else { return false }
        return destination.scheme?.lowercased() == "https" && destination.user == nil && destination.password == nil &&
            destination.host?.lowercased() == original.host?.lowercased() && (destination.port ?? 443) == (original.port ?? 443)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.permitsRedirect(from: task.originalRequest?.url, to: request.url) ? request : nil)
    }
}

protocol NewsService {
    func library() async throws -> (feeds: [Feed], folders: [Folder])
    func articles() async throws -> [Article]
    func send(_ mutations: [Mutation]) async throws
    func refreshedArticles(existing: [Article]) async throws -> [Article]
}
extension NewsService {
    func refreshedArticles(existing: [Article]) async throws -> [Article] { try await articles() }
}

struct NewsAPI: NewsService {
    let account: Account
    let session: URLSession
    private let fresh: FreshAPI
    init(account: Account, session: URLSession = NewsHTTPTransport.session) {
        self.account = account; self.session = session
        fresh = FreshAPI(account: account, session: session)
    }
    func library() async throws -> (feeds: [Feed], folders: [Folder]) {
        if account.service == "freshrss" { return try await fresh.library() }
        async let feeds = feeds()
        async let folders = folders()
        return try await (feeds, folders)
    }
    func request(_ route: String, method: String = "GET", query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> Data {
        if account.service == "freshrss" { return try await fresh.legacy(route, method: method, body: body) }
        let base = account.server.appendingPathComponent("index.php/apps/news/api/v1-3")
        var components = URLComponents(url: base.appendingPathComponent(route), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = 45
        request.setValue("Basic " + Data("\(account.username):\(account.password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw NewsError.badResponse }
        guard (200..<300).contains(response.statusCode) else { throw NewsError.status(response.statusCode) }
        return data
    }
    func feeds() async throws -> [Feed] { struct Result: Decodable { let feeds: [Feed] }; return try JSONDecoder().decode(Result.self, from: await request("feeds")).feeds }
    func folders() async throws -> [Folder] { struct Result: Decodable { let folders: [Folder] }; return try JSONDecoder().decode(Result.self, from: await request("folders")).folders }
    func articles() async throws -> [Article] {
        if account.service == "freshrss" { return try await fresh.articles() }
        struct Result: Decodable { let items: [Article] }
        var result: [Int: Article] = [:]
        // Paginate all server-retained items, including read articles, for offline browsing.
        var offset = 0
        while true {
            let query = ["type": "3", "getRead": "true", "batchSize": "200", "offset": String(offset)]
            let data = try await request("items", query: query.map { URLQueryItem(name: $0.key, value: $0.value) })
            let page = try JSONDecoder().decode(Result.self, from: data).items
            for item in page { result[item.id] = item }
            guard page.count >= 200, let minimum = page.map(\.id).min() else { break }
            guard offset == 0 || minimum < offset else { throw NewsError.badResponse }
            offset = minimum
        }
        return Array(result.values)
    }
    func refreshedArticles(existing: [Article]) async throws -> [Article] {
        if existing.isEmpty { return try await articles() }
        if account.service == "freshrss" { return try await fresh.incremental(existing) }
        guard let cursor = existing.compactMap(\.lastModified).max() else { return try await articles() }
        struct Result: Decodable { let items: [Article] }
        let data = try await request("items/updated", query: [URLQueryItem(name: "type", value: "3"), URLQueryItem(name: "id", value: "0"), URLQueryItem(name: "lastModified", value: String(max(0, Int(cursor) - 1)))])
        let changed = try JSONDecoder().decode(Result.self, from: data).items
        var items = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        for item in changed { items[item.id] = item }
        return Array(items.values)
    }
    func removeFeed(_ id: Int) async throws { _ = try await request("feeds/\(id)", method: "DELETE") }
    func moveFeed(_ id: Int, folderID: Int, folderName: String, oldName: String) async throws {
        _ = try await request("feeds/\(id)/move", method: "PUT", body: ["folderId": folderID, "folderName": folderName, "oldName": oldName])
    }
    func renameFolder(_ folder: Folder, name: String) async throws {
        _ = try await request("folders/\(folder.id)", method: "PUT", body: ["name": name, "oldName": folder.name])
    }
    func removeFolder(_ folder: Folder) async throws {
        _ = try await request("folders/\(folder.id)", method: "DELETE", body: ["oldName": folder.name])
    }
    func send(_ mutations: [Mutation]) async throws {
        if account.service == "freshrss" { try await fresh.send(mutations); return }
        for kind in [Mutation.Kind.read, .star] {
            for value in [true, false] {
                let ids = mutations.filter { $0.kind == kind && $0.value == value }.map(\.articleId)
                guard !ids.isEmpty else { continue }
                let state = kind == .read ? (value ? "read" : "unread") : (value ? "starred" : "unstarred")
                _ = try await request("items/\(state)/multiple", method: "PUT", body: [kind == .read ? "items" : "itemIds": ids])
            }
        }
    }
}
enum AccountVault {
    static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "net.jwalter.LotsOfReading", kSecAttrAccount as String: "nextcloud"]
    static func load() -> Account? {
        var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }
    static func save(_ account: Account) throws {
        let data = try JSONEncoder().encode(account)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query; q[kSecValueData as String] = data; q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw NewsError.keychain }; return
        }
        guard status == errSecSuccess else { throw NewsError.keychain }
    }
    static var collectionQuery: [String: Any] { var q = query; q[kSecAttrAccount as String] = "accounts-v2"; return q }
    static func loadAll() -> [Account] {
        var q = collectionQuery; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
           let accounts = try? JSONDecoder().decode([Account].self, from: data) { return accounts }
        return load().map { [$0] } ?? []
    }
    static func saveAll(_ accounts: [Account]) throws {
        let data = try JSONEncoder().encode(accounts)
        let status = SecItemUpdate(collectionQuery as CFDictionary, [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as CFDictionary)
        if status == errSecItemNotFound {
            var q = collectionQuery; q[kSecValueData as String] = data; q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw NewsError.keychain }
        } else if status != errSecSuccess { throw NewsError.keychain }
        SecItemDelete(query as CFDictionary)
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
}

actor FreshAPI {
    let account: Account
    let session: URLSession
    private var authentication: Task<String, Error>?
    private var writeToken: String?
    init(account: Account, session: URLSession) { self.account = account; self.session = session }
    var base: URL { account.server.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).hasSuffix("greader.php") ? account.server : account.server.appendingPathComponent("api/greader.php") }
    func call(_ route: String, auth: String? = nil, fields: [String: String]? = nil, query: [String: String] = [:], repeated: [URLQueryItem] = []) async throws -> Data {
        var components = URLComponents(url: base.appendingPathComponent(route), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: components.url!); request.timeoutInterval = 45
        if let auth { request.setValue("GoogleLogin auth=" + auth, forHTTPHeaderField: "Authorization") }
        if let fields {
            request.httpMethod = "POST"
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            let pairs = fields.map { URLQueryItem(name: $0.key, value: $0.value) } + repeated
            request.httpBody = pairs.map { $0.name.addingPercentEncoding(withAllowedCharacters: allowed)! + "=" + ($0.value ?? "").addingPercentEncoding(withAllowedCharacters: allowed)! }.joined(separator: "&").data(using: .utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw NewsError.badResponse }
        guard (200..<300).contains(response.statusCode) else { throw NewsError.status(response.statusCode) }
        return data
    }
    func login() async throws -> String {
        if let authentication { return try await authentication.value }
        let task = Task { () throws -> String in
            let data = try await call("accounts/ClientLogin", fields: ["Email": account.username, "Passwd": account.password])
            guard let line = String(decoding: data, as: UTF8.self).split(separator: "\n").first(where: { $0.hasPrefix("Auth=") }) else { throw NewsError.status(401) }
            let token = String(line.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { throw NewsError.status(401) }; return token
        }
        authentication = task
        do { return try await task.value } catch { authentication = nil; throw error }
    }
    func token(_ auth: String) async throws -> String {
        if let writeToken { return writeToken }
        let token = String(decoding: try await call("reader/api/0/token", auth: auth), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw NewsError.badResponse }
        writeToken = token; return token
    }
    func send(_ mutations: [Mutation]) async throws {
        let auth = try await login(), token = try await token(auth)
        for kind in [Mutation.Kind.read, .star] {
            for value in [true, false] {
                let changes = mutations.filter { $0.kind == kind && $0.value == value }
                guard !changes.isEmpty else { continue }
                let fields = ["T": token, value ? "a" : "r": "user/-/state/com.google/" + (kind == .read ? "read" : "starred")]
                let items = changes.map { URLQueryItem(name: "i", value: "tag:google.com,2005:reader/item/" + String(format: "%016llx", Int64($0.articleId))) }
                try requireOK(await call("reader/api/0/edit-tag", auth: auth, fields: fields, repeated: items))
            }
        }
    }
    func requireOK(_ data: Data) throws {
        guard String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "OK" else { throw NewsError.badResponse }
    }
    func json(_ data: Data) throws -> [String: Any] {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw NewsError.badResponse }; return value
    }
    static func folderID(_ name: String) -> Int {
        // Deterministic across launches and unaffected by folder insertion/order.
        let hash = name.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return Int(hash & 0x7fffffffffffffff)
    }
    func library() async throws -> (feeds: [Feed], folders: [Folder]) {
        let auth = try await login()
        guard let subs = try json(await call("reader/api/0/subscription/list", auth: auth, query: ["output": "json"]))["subscriptions"] as? [[String: Any]],
              let tags = try json(await call("reader/api/0/tag/list", auth: auth, query: ["output": "json"]))["tags"] as? [[String: Any]] else { throw NewsError.badResponse }
        var names = Set(subs.flatMap { ($0["categories"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String } })
        for tag in tags where tag["type"] as? String == "folder" {
            if let id = tag["id"] as? String, let range = id.range(of: "/label/") { names.insert(String(id[range.upperBound...])) }
        }
        let folders = names.sorted().map { Folder(id: Self.folderID($0), name: $0) }
        let feeds = try subs.map { sub -> Feed in
            guard let id = sub["id"] as? String, id.hasPrefix("feed/"), let number = Int(id.dropFirst(5)) else { throw NewsError.badResponse }
            let label = (sub["categories"] as? [[String: Any]])?.first?["label"] as? String
            return Feed(id: number, title: sub["title"] as? String ?? "Feed", folderId: label.map(Self.folderID), faviconLink: sub["iconUrl"] as? String, url: sub["url"] as? String)
        }
        return (feeds, folders)
    }
    func legacy(_ route: String, method: String, body: [String: Any]?) async throws -> Data {
        let auth = try await login()
        if method == "GET" {
            let library = try await library()
            if route == "folders" { return try JSONEncoder().encode(["folders": library.folders]) }
            guard route == "feeds" else { throw NewsError.badResponse }
            return try JSONEncoder().encode(["feeds": library.feeds])
        }
        let token = try await token(auth)
        var fields = ["T": token]
        var endpoint = "edit-tag"
        if route.hasPrefix("items/") {
            let parts = route.split(separator: "/")
            guard let id = Int(parts[1]) else { throw NewsError.badResponse }
            fields["i"] = "tag:google.com,2005:reader/item/" + String(format: "%016llx", Int64(id))
            let action = String(parts[2])
            fields[action == "read" || action == "star" ? "a" : "r"] = "user/-/state/com.google/" + (action == "read" || action == "unread" ? "read" : "starred")
        } else if route.hasPrefix("feeds/") {
            endpoint = "subscription/edit"
            fields["ac"] = method == "DELETE" ? "unsubscribe" : "edit"; fields["s"] = "feed/" + String(route.split(separator: "/")[1])
            fields["t"] = body?["feedTitle"] as? String
            if route.hasSuffix("/move") {
                fields["a"] = "user/-/label/" + (body?["folderName"] as? String ?? "")
                if let old = body?["oldName"] as? String, !old.isEmpty { fields["r"] = "user/-/label/" + old }
            }
        } else if route.hasPrefix("folders/") {
            fields["s"] = "user/-/label/" + (body?["oldName"] as? String ?? "")
            endpoint = method == "DELETE" ? "disable-tag" : "rename-tag"
            if method != "DELETE" { fields["dest"] = "user/-/label/" + (body?["name"] as? String ?? "") }
        } else if route == "feeds" {
            endpoint = "subscription/edit"; fields["ac"] = "subscribe"
            guard let url = FeedAddress.url(body?["url"] as? String ?? "") else { throw NewsError.invalidFeed }
            fields["s"] = "feed/" + url.absoluteString
            if let name = body?["folderName"] as? String, !name.isEmpty { fields["a"] = "user/-/label/" + name }
        } else {
            throw NewsError.unsupportedFolderCreation
        }
        let data: Data
        do { data = try await call("reader/api/0/" + endpoint, auth: auth, fields: fields) }
        catch NewsError.status(400) where route == "feeds" && method == "POST" {
            throw NewsError.subscriptionRejected(jsonFeed: FeedAddress.url(body?["url"] as? String ?? "")?.pathExtension.lowercased() == "json")
        }
        guard String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "OK" else { throw NewsError.badResponse }
        return data
    }
    func articles() async throws -> [Article] {
        let auth = try await login()
        var result: [Int: Article] = [:], continuation: String?, seen = Set<String>()
        repeat {
            var query = ["output": "json", "n": "200"]
            query["c"] = continuation
            let page = try json(await call("reader/api/0/stream/contents/reading-list", auth: auth, query: query))
            guard let items = page["items"] as? [[String: Any]] else { throw NewsError.badResponse }
            for item in try parseItems(items) { result[item.id] = item }
            continuation = page["continuation"] as? String
            if continuation == "" { continuation = nil }
            if let continuation, !seen.insert(continuation).inserted { throw NewsError.badResponse }
        } while continuation != nil
        return Array(result.values)
    }
    func parseItems(_ items: [[String: Any]]) throws -> [Article] {
        var result: [Int: Article] = [:]
        for item in items {
                guard let raw = item["id"] as? String, let hex = raw.split(separator: "/").last, let id = Int(hex, radix: 16), let origin = item["origin"] as? [String: Any], let stream = origin["streamId"] as? String, let feed = Int(stream.replacingOccurrences(of: "feed/", with: "")) else { throw NewsError.badResponse }
                let categories = item["categories"] as? [String] ?? []
                let content = item["summary"] as? [String: Any] ?? item["content"] as? [String: Any]
                let link = (item["alternate"] as? [[String: Any]])?.first?["href"] as? String
                let enclosure = (item["enclosure"] as? [[String: Any]])?.first
                result[id] = Article(id: id, feedId: feed, title: item["title"] as? String, body: content?["content"] as? String, url: link, author: item["author"] as? String, pubDate: (item["published"] as? NSNumber)?.doubleValue, enclosureLink: enclosure?["href"] as? String, enclosureMime: enclosure?["type"] as? String, unread: !categories.contains(where: { $0.hasSuffix("/state/com.google/read") }), starred: categories.contains(where: { $0.hasSuffix("/state/com.google/starred") }))
            }
        return Array(result.values)
    }
    func itemIDs(_ stream: String) async throws -> Set<Int> {
        let auth = try await login()
        var ids = Set<Int>(), continuation: String?, seen = Set<String>()
        repeat {
            var query = ["s": "user/-/state/com.google/" + stream, "n": "10000", "output": "json"]
            query["c"] = continuation
            let page = try json(await call("reader/api/0/stream/items/ids", auth: auth, query: query))
            guard let refs = page["itemRefs"] as? [[String: Any]] else { throw NewsError.badResponse }
            for ref in refs {
                guard let raw = ref["id"] as? String, let id = Int(raw) else { throw NewsError.badResponse }; ids.insert(id)
            }
            continuation = page["continuation"] as? String
            if continuation == "" { continuation = nil }
            if let continuation, !seen.insert(continuation).inserted { throw NewsError.badResponse }
        } while continuation != nil
        return ids
    }
    func incremental(_ existing: [Article]) async throws -> [Article] {
        // Reconcile lightweight ID sets, fetching article bodies only for unknown IDs.
        let all = try await itemIDs("reading-list")
        let unread = try await itemIDs("unread")
        let starred = try await itemIDs("starred")
        var result = Dictionary(uniqueKeysWithValues: existing.filter { all.contains($0.id) }.map { ($0.id, $0) })
        let missing = all.subtracting(result.keys).sorted()
        let auth = try await login()
        for start in stride(from: 0, to: missing.count, by: 200) {
            let ids = missing[start..<min(start + 200, missing.count)]
            let data = try await call("reader/api/0/stream/items/contents", auth: auth, fields: [:], repeated: ids.map { URLQueryItem(name: "i", value: String($0)) })
            guard let items = try json(data)["items"] as? [[String: Any]] else { throw NewsError.badResponse }
            for item in try parseItems(items) { result[item.id] = item }
        }
        return result.values.map { item in var item = item; item.unread = unread.contains(item.id); item.starred = starred.contains(item.id); return item }
    }

}
