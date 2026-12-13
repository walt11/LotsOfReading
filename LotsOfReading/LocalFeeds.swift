import Foundation
import CryptoKit

struct LocalFeedState: Codable {
    var etag: String?
    var modified: String?
    var checked: Date?
    var error: String?
}

struct ParsedFeed {
    let title: String
    let icon: String?
    let articles: [Article]
}

struct LocalFeedResponse {
    let feed: ParsedFeed? // nil for HTTP 304
    let state: LocalFeedState
}

enum LocalFeedError: LocalizedError {
    case invalidDocument, tooLarge, duplicate, invalidFolder, http(Int)
    var errorDescription: String? {
        switch self {
        case .invalidDocument: return "This address did not return a valid RSS, Atom, or JSON feed. Try Find feeds with the website address."
        case .tooLarge: return "This feed is too large to download (maximum 8 MB)."
        case .duplicate: return "This feed is already in your subscriptions."
        case .invalidFolder: return "Choose an existing folder or enter a new folder name."
        case .http(let code): return "The feed returned HTTP \(code). Check its address or try again later."
        }
    }
}

struct LocalFeedClient {
    let session: URLSession
    init(session: URLSession? = nil) {
        if let session { self.session = session }
        else {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil; config.urlCredentialStorage = nil
            config.timeoutIntervalForRequest = 25
            self.session = URLSession(configuration: config)
        }
    }
    func fetch(_ feed: Feed, state: LocalFeedState?) async throws -> LocalFeedResponse {
        guard let url = WebContent.validURL(feed.url) else { throw NewsError.invalidFeed }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("LotsOfReading/1.0 (RSS Reader)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/feed+json, application/json, application/atom+xml, application/rss+xml, application/xml, text/xml;q=0.9, */*;q=0.1", forHTTPHeaderField: "Accept")
        request.setValue(state?.etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(state?.modified, forHTTPHeaderField: "If-Modified-Since")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw LocalFeedError.invalidDocument }
        if response.statusCode == 304 {
            var unchanged = state ?? LocalFeedState(); unchanged.checked = Date(); unchanged.error = nil
            return LocalFeedResponse(feed: nil, state: unchanged)
        }
        guard (200..<300).contains(response.statusCode) else { throw LocalFeedError.http(response.statusCode) }
        guard response.expectedContentLength <= 8_000_000 else { throw LocalFeedError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 8_000_000 else { throw LocalFeedError.tooLarge }
            data.append(byte)
            if data.count % 65536 == 0 { try Task.checkCancellation() }
        }
        let parsed = try FeedParser.parse(data, url: response.url ?? url, feedID: feed.id)
        return LocalFeedResponse(feed: parsed, state: LocalFeedState(etag: response.value(forHTTPHeaderField: "ETag"), modified: response.value(forHTTPHeaderField: "Last-Modified"), checked: Date()))
    }
    static func key(_ value: String) -> Int {
        let bytes = SHA256.hash(data: Data(value.utf8)).prefix(8)
        return max(1, Int(bytes.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) } & UInt64(Int.max)))
    }
    static func normalizedURL(_ value: String) -> String {
        guard var parts = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines)) else { return value }
        parts.fragment = nil; parts.scheme = parts.scheme?.lowercased(); parts.host = parts.host?.lowercased()
        if (parts.scheme == "https" && parts.port == 443) || (parts.scheme == "http" && parts.port == 80) { parts.port = nil }
        if parts.path.isEmpty { parts.path = "/" }
        return parts.string ?? value
    }
}

/// Bounded parser for RSS 2, RSS 1, Atom, and JSON Feed 1/1.1. Feed HTML is sanitized by the reader.
final class FeedParser: NSObject, XMLParserDelegate {
    private final class Node {
        let name: String
        let attributes: [String: String]
        let base: URL
        var capturesMarkup = false
        var children: [Node] = []
        var content = ""
        var text = ""
        init(name: String, attributes: [String: String], base: URL) { self.name = name; self.attributes = attributes; self.base = base }
        var local: String { name.split(separator: ":").last.map(String.init) ?? name }
        func child(_ name: String) -> Node? { children.first { $0.name == name } ?? children.first { $0.local == name } }
        func value(_ name: String) -> String? { child(name)?.text.trimmingCharacters(in: .whitespacesAndNewlines).nonempty }
        func url(_ value: String?) -> String? {
            guard let value, let resolved = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: base)?.absoluteURL else { return nil }
            return WebContent.validURL(resolved.absoluteString)?.absoluteString
        }
        var markup: String {
            let attrs = attributes.filter { !$0.key.hasPrefix("xmlns") }.map { key, value in
                let value = ["src", "href", "data-src"].contains(key) ? (url(value) ?? value) : value
                return " \(key)=\"\(FeedParser.escape(value))\""
            }.joined()
            return "<\(local)\(attrs)>\(content)</\(local)>"
        }
    }
    private let source: URL
    private var stack: [Node] = []
    private var root: Node?
    private var count = 0
    private var expandedSize = 0
    private var rejected = false
    private init(source: URL) { self.source = source }
    static func parse(_ data: Data, url: URL, feedID: Int) throws -> ParsedFeed {
        guard data.count <= 8_000_000 else { throw LocalFeedError.tooLarge }
        if let document = JSONFeedFormat.document(data) { return parseJSON(document, url: url, feedID: feedID) }
        // Feed documents need no DTD. Reject it before XMLParser can expand entities,
        // including UTF-16/32 documents, whose ASCII delimiters contain zero bytes.
        guard Data(data.filter { $0 != 0 }).range(of: Data("<!DOCTYPE".utf8)) == nil else { throw LocalFeedError.invalidDocument }
        let delegate = FeedParser(source: url)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false; parser.externalEntityResolvingPolicy = .never; parser.delegate = delegate
        guard parser.parse(), !delegate.rejected, let root = delegate.root else { throw LocalFeedError.invalidDocument }
        let atom = root.local == "feed"
        guard atom || root.local == "rss" || root.local == "rdf" else { throw LocalFeedError.invalidDocument }
        guard let channel = atom ? root : root.child("channel") else { throw LocalFeedError.invalidDocument }
        let entries = (atom ? root.children : root.local == "rdf" ? root.children : channel.children).filter { $0.local == (atom ? "entry" : "item") }
        var articles: [Article] = [], seen = Set<Int>()
        for item in entries {
            let links = item.children.filter { $0.local == "link" }
            let alternate = links.first { ($0.attributes["rel"] ?? "alternate") == "alternate" && ($0.attributes["type"] == nil || $0.attributes["type"] == "text/html" || $0.attributes["type"] == "application/xhtml+xml") }
            let guid = item.child("guid")
            let link = atom ? alternate.flatMap { $0.url($0.attributes["href"]) } : item.child("link").flatMap { $0.url($0.text) } ?? ((guid?.attributes["ispermalink"] ?? "true") == "false" ? nil : guid.flatMap { $0.url($0.text) })
            let content = atom ? item.child("content") ?? item.child("summary") : item.child("content:encoded") ?? item.child("description")
            let title = item.value("title") ?? "Untitled article"
            let rawDate = item.value(atom ? "published" : "pubdate") ?? item.value(atom ? "updated" : "dc:date")
            let identity = item.value(atom ? "id" : "guid") ?? item.attributes["rdf:about"] ?? link ?? [title, rawDate ?? "", content?.text ?? ""].joined(separator: "|")
            let id = LocalFeedClient.key("\(feedID)|\(identity)")
            guard seen.insert(id).inserted else { continue }
            var body = content.map { node in atom && (node.attributes["type"] ?? "text") == "text" ? "<p>\(escape(node.text))</p>" : (node.children.isEmpty ? node.text : node.content) }
            // Relative images and links inherit xml:base from their content element.
            if let base = content?.base { body = body.map { resolveHTMLURLs($0, base: base) } }
            let enclosure = atom ? links.first { $0.attributes["rel"] == "enclosure" } : item.child("enclosure")
            let media = item.children + (item.child("media:group")?.children ?? [])
            let thumbnail = media.first { $0.name == "media:thumbnail" } ?? media.first { $0.name == "media:content" && ($0.attributes["medium"] == "image" || $0.attributes["type"]?.hasPrefix("image/") == true) }
            let author = atom ? (item.child("author")?.value("name") ?? channel.child("author")?.value("name")) : (item.value("dc:creator") ?? item.value("author"))
            articles.append(Article(id: id, feedId: feedID, title: title, body: body, url: link, author: author, pubDate: date(rawDate)?.timeIntervalSince1970, mediaThumbnail: thumbnail.flatMap { $0.url($0.attributes["url"]) }, enclosureLink: enclosure.flatMap { $0.url($0.attributes[atom ? "href" : "url"]) }, enclosureMime: enclosure?.attributes["type"], unread: true, starred: false))
        }
        let website = atom ? channel.children.first { $0.local == "link" && ($0.attributes["rel"] ?? "alternate") == "alternate" }.flatMap { $0.url($0.attributes["href"]) } : channel.child("link").flatMap { $0.url($0.text) }
        let iconNode = channel.child("icon") ?? channel.child("logo") ?? channel.child("image")?.child("url")
        let icon = iconNode.flatMap { $0.url($0.text) } ?? URL(string: "/favicon.ico", relativeTo: URL(string: website ?? url.absoluteString))?.absoluteURL.absoluteString
        return ParsedFeed(title: channel.value("title")?.plainText.nonempty ?? url.host ?? "Feed", icon: icon, articles: articles)
    }
    private static func parseJSON(_ document: [String: Any], url: URL, feedID: Int) -> ParsedFeed {
        func address(_ value: Any?, base: URL) -> String? {
            guard let value = value as? String, !value.isEmpty, let resolved = URL(string: value, relativeTo: base)?.absoluteURL else { return nil }
            return WebContent.validURL(resolved.absoluteString)?.absoluteString
        }
        func authors(_ object: [String: Any]) -> String? {
            let authors = object["authors"] as? [[String: Any]] ?? (object["author"] as? [String: Any]).map { [$0] } ?? []
            return authors.compactMap { ($0["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonempty }.joined(separator: ", ").nonempty
        }
        let fallbackAuthor = authors(document)
        var seen = Set<Int>(), articles: [Article] = []
        for item in document["items"] as? [[String: Any]] ?? [] {
            guard let identity = item["id"] as? String, !identity.isEmpty else { continue }
            let html = (item["content_html"] as? String)?.nonempty
            let text = item["content_text"] as? String
            guard html != nil || text != nil else { continue }
            let id = LocalFeedClient.key("\(feedID)|\(identity)")
            guard seen.insert(id).inserted else { continue }
            let link = address(item["url"], base: url) ?? address(item["external_url"], base: url)
            let articleBase = link.flatMap(URL.init(string:)) ?? url
            let body = html.map { resolveHTMLURLs($0, base: articleBase) } ?? "<p>" + escape(text ?? "").replacingOccurrences(of: "\n", with: "<br>") + "</p>"
            let attachments = (item["attachments"] as? [[String: Any]] ?? []).filter { address($0["url"], base: articleBase) != nil && $0["mime_type"] is String }
            let imageAttachment = attachments.first { ($0["mime_type"] as? String)?.lowercased().hasPrefix("image/") == true }
            let image = address(item["image"], base: articleBase) ?? address(item["banner_image"], base: articleBase) ?? address(imageAttachment?["url"], base: articleBase)
            articles.append(Article(id: id, feedId: feedID, title: (item["title"] as? String).map(escape), body: body,
                url: link, author: authors(item) ?? fallbackAuthor,
                pubDate: date(item["date_published"] as? String)?.timeIntervalSince1970 ?? date(item["date_modified"] as? String)?.timeIntervalSince1970,
                mediaThumbnail: image, enclosureLink: address(attachments.first?["url"], base: articleBase),
                enclosureMime: attachments.first?["mime_type"] as? String, unread: true, starred: false))
        }
        let website = address(document["home_page_url"], base: url).flatMap(URL.init(string:)) ?? url
        let icon = address(document["favicon"], base: url) ?? address(document["icon"], base: url) ?? URL(string: "/favicon.ico", relativeTo: website)?.absoluteURL.absoluteString
        return ParsedFeed(title: (document["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonempty ?? url.host ?? "Feed", icon: icon, articles: articles)
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        count += 1
        guard stack.count < 64, count <= 100_000 else { rejected = true; parser.abortParsing(); return }
        let attrs = Dictionary(attributeDict.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        let parentBase = stack.last?.base ?? source
        let base = attrs["xml:base"].flatMap { URL(string: $0, relativeTo: parentBase)?.absoluteURL } ?? parentBase
        let prefix: String
        switch namespaceURI {
        case "http://purl.org/rss/1.0/modules/content/": prefix = "content:"
        case "http://purl.org/dc/elements/1.1/": prefix = "dc:"
        case "http://search.yahoo.com/mrss/": prefix = "media:"
        default: prefix = ""
        }
        let node = Node(name: prefix + elementName.lowercased(), attributes: attrs, base: base)
        node.capturesMarkup = stack.last?.capturesMarkup == true || ["content", "encoded", "summary", "description", "title"].contains(node.local)
        if let parent = stack.last { parent.children.append(node) } else { root = node }
        stack.append(node)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
        if stack.last?.capturesMarkup == true { stack.last?.content += Self.escape(string) }
        expandedSize += string.utf8.count
        if expandedSize > 32_000_000 { rejected = true; parser.abortParsing() }
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { self.parser(parser, foundCharacters: String(decoding: CDATABlock, as: UTF8.self)) }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard let node = stack.popLast() else { return }
        if let parent = stack.last, parent.capturesMarkup {
            let markup = node.markup
            parent.content += markup; parent.text += node.text
            expandedSize += markup.utf8.count + node.text.utf8.count
            if expandedSize > 32_000_000 { rejected = true; parser.abortParsing() }
        }
    }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { rejected = true; parser.abortParsing() }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { rejected = true; parser.abortParsing() }
    static func escape(_ value: String) -> String { value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    private static func resolveHTMLURLs(_ html: String, base: URL) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\b(src|href|data-src)\s*=\s*(["'])(.*?)\2"#, options: .caseInsensitive) else { return html }
        var result = html
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).reversed() {
            let raw = (html as NSString).substring(with: match.range(at: 3)).decodingEntities
            if let url = URL(string: raw, relativeTo: base)?.absoluteURL, WebContent.validURL(url.absoluteString) != nil, let range = Range(match.range(at: 3), in: result) { result.replaceSubrange(range, with: escape(url.absoluteString)) }
        }
        return result
    }
    private static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: value) { return date }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm Z", "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yy HH:mm:ss Z", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd"] {
            formatter.dateFormat = format; if let date = formatter.date(from: value) { return date }
        }
        return nil
    }
}
private extension String { var nonempty: String? { isEmpty ? nil : self } }

extension NewsStore {
    func localFolder(_ value: String) throws -> Int {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LocalFeedError.invalidFolder }
        if let existing = snapshot.folders.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) { return existing.id }
        let id = (snapshot.folders.map(\.id).max() ?? 0) + 1
        snapshot.folders.append(Folder(id: id, name: name)); return id
    }
    func addLocalFeed(url: String, folder: Int, title: String? = nil) async throws {
        let url = LocalFeedClient.normalizedURL(try Self.validFeedURL(url))
        guard !snapshot.feeds.contains(where: { LocalFeedClient.normalizedURL($0.url ?? "") == url }) else { throw LocalFeedError.duplicate }
        let token = generation
        var feed = Feed(id: LocalFeedClient.key(url), title: title ?? "Feed", folderId: folder == 0 ? nil : folder, url: url)
        let result = try await localClient.fetch(feed, state: nil)
        try Task.checkCancellation()
        guard token == generation else { throw CancellationError() }
        guard !snapshot.feeds.contains(where: { $0.id == feed.id }) else { throw LocalFeedError.duplicate }
        guard let parsed = result.feed else { throw LocalFeedError.invalidDocument }
        feed.title = title?.nonempty ?? parsed.title; feed.faviconLink = parsed.icon
        if !snapshot.folders.contains(where: { $0.id == folder }) { feed.folderId = nil }
        snapshot.feeds.append(feed)
        mergeLocalArticles(parsed.articles)
        if snapshot.localFeedStates == nil { snapshot.localFeedStates = [:] }
        snapshot.localFeedStates?[feed.id] = result.state
        persist(); startOfflineDownloads()
    }
    func mergeLocalArticles(_ articles: [Article]) {
        var positions = Dictionary(uniqueKeysWithValues: snapshot.articles.enumerated().map { ($0.element.id, $0.offset) })
        for var article in articles {
            if let index = positions[article.id] {
                let old = snapshot.articles[index]
                article.unread = old.unread; article.starred = old.starred
                article.pubDate = article.pubDate ?? old.pubDate
                snapshot.articles[index] = article
            } else {
                article.pubDate = article.pubDate ?? Date().timeIntervalSince1970
                positions[article.id] = snapshot.articles.count; snapshot.articles.append(article)
            }
        }
    }
    func refreshLocalFeeds() async {
        guard !syncing else { return }
        syncing = true
        let token = generation, hadSync = snapshot.lastSync != nil
        // Save completed feeds even if iOS expires a background refresh partway through.
        defer { if token == generation { syncing = false; persist() } }
        var failures: [String] = [], successes = 0
        let previous = Set(snapshot.articles.map(\.id))
        for feed in snapshot.feeds {
            do {
                try Task.checkCancellation()
                let result = try await localClient.fetch(feed, state: snapshot.localFeedStates?[feed.id])
                guard token == generation else { return }
                try Task.checkCancellation()
                // A user may unsubscribe or edit a feed while its download is in flight.
                guard let index = snapshot.feeds.firstIndex(where: { $0.id == feed.id }) else { continue }
                if let parsed = result.feed {
                    mergeLocalArticles(parsed.articles)
                    snapshot.feeds[index].faviconLink = parsed.icon
                }
                if snapshot.localFeedStates == nil { snapshot.localFeedStates = [:] }
                snapshot.localFeedStates?[feed.id] = result.state
                successes += 1
            } catch {
                guard token == generation, !Task.isCancelled else { return }
                guard snapshot.feeds.contains(where: { $0.id == feed.id }) else { continue }
                var state = snapshot.localFeedStates?[feed.id] ?? LocalFeedState()
                state.error = error.localizedDescription
                if snapshot.localFeedStates == nil { snapshot.localFeedStates = [:] }
                snapshot.localFeedStates?[feed.id] = state
                failures.append(feed.title)
            }
        }
        guard token == generation else { return }
        if successes > 0 || snapshot.feeds.isEmpty { snapshot.lastSync = Date() }
        error = failures.isEmpty ? nil : "Could not refresh \(failures.count) feed\(failures.count == 1 ? "" : "s"): \(failures.prefix(3).joined(separator: ", ")). Saved articles are still available. See Feed settings for details."
        if hadSync { await notifyNewArticles(snapshot.articles.filter { !previous.contains($0.id) }) }
        guard token == generation else { return }
        startOfflineDownloads()
    }
}
