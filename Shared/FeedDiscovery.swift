import Foundation

struct DiscoveredFeed: Identifiable, Hashable {
    var id: String { url.absoluteString }
    let title: String
    let url: URL
}
enum DiscoveryError: LocalizedError {
    case invalidURL, noFeeds, http(Int), tooLarge
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Enter a valid HTTP or HTTPS website or feed address."
        case .noFeeds: return "No RSS, Atom, or JSON feeds were found on that page. Try the direct feed address."
        case .http(404), .http(410): return "This feed link is no longer available. Copy a new link from its publisher and check that sharing is enabled."
        case .http(let status): return "The feed website returned HTTP \(status). Check the address or try again later."
        case .tooLarge: return "This feed is too large to download (maximum 8 MB)."
        }
    }
}
enum FeedDiscovery {
    static func subscriptionURL(_ value: String, session: URLSession = .shared) async throws -> URL {
        guard let url = FeedAddress.url(value) else { throw DiscoveryError.invalidURL }
        // Reeder's sharing page advertises JSON rather than RSS/Atom. Resolve the
        // advertised link instead of asking the server to subscribe to the HTML page.
        if url.host?.lowercased() == "reederapp.net", url.pathExtension.lowercased() != "json", url.path != "/", !url.path.isEmpty {
            let feeds = try await discover(url.absoluteString, session: session)
            guard feeds.count == 1 else { throw DiscoveryError.noFeeds }
            return feeds[0].url
        }
        return url
    }
    static func discover(_ value: String, session: URLSession = .shared) async throws -> [DiscoveredFeed] {
        guard let url = FeedAddress.url(value) else { throw DiscoveryError.invalidURL }
        var request = URLRequest(url: url); request.timeoutInterval = 20
        request.setValue("application/feed+json, application/json, application/rss+xml, application/atom+xml, text/html;q=0.9, */*;q=0.1", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw DiscoveryError.noFeeds }
        guard (200..<300).contains(response.statusCode) else { throw DiscoveryError.http(response.statusCode) }
        guard response.expectedContentLength <= 8_000_000 else { throw DiscoveryError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 8_000_000 else { throw DiscoveryError.tooLarge }
            data.append(byte)
            if data.count % 65536 == 0 { try Task.checkCancellation() }
        }
        let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let base = response.url ?? url
        let result = parse(html, base: base)
        guard !result.isEmpty else { throw DiscoveryError.noFeeds }; return result
    }
    static func parse(_ html: String, base: URL) -> [DiscoveredFeed] {
        if let document = JSONFeedFormat.document(Data(html.utf8)), let title = document["title"] as? String {
            return [DiscoveredFeed(title: title, url: base)]
        }
        if html.range(of: #"<(rss|feed|rdf:RDF)(\s|>)"#, options: [.regularExpression, .caseInsensitive]) != nil { return [DiscoveredFeed(title: base.host ?? "Feed", url: base)] }
        guard let links = try? NSRegularExpression(pattern: #"<link\b[^>]*>"#, options: .caseInsensitive), let attributes = try? NSRegularExpression(pattern: #"([a-zA-Z-]+)\s*=\s*["']([^"']+)["']"#) else { return [] }
        let ns = html as NSString
        var feeds: [DiscoveredFeed] = [], seen = Set<String>()
        for match in links.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range) as NSString
            var attrs: [String: String] = [:]
            for item in attributes.matches(in: tag as String, range: NSRange(location: 0, length: tag.length)) { attrs[tag.substring(with: item.range(at: 1)).lowercased()] = tag.substring(with: item.range(at: 2)).replacingOccurrences(of: "&amp;", with: "&") }
            let type = attrs["type"]?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
            let alternate = attrs["rel"]?.lowercased().split(whereSeparator: { $0.isWhitespace }).contains("alternate") == true
            let supported = ["application/rss+xml", "application/atom+xml", "application/rdf+xml", "application/feed+json"].contains(type) || (type == "application/json" && alternate)
            guard supported, let href = attrs["href"], let url = URL(string: href, relativeTo: base)?.absoluteURL, ["http", "https"].contains(url.scheme ?? ""), url.user == nil, url.password == nil, seen.insert(url.absoluteString).inserted else { continue }
            feeds.append(DiscoveredFeed(title: attrs["title"] ?? url.absoluteString, url: url))
        }
        return feeds
    }
}

/// Normalize subscription wrappers and line-wrapped pasted URLs without changing
/// case-sensitive identifiers, query values, or percent escapes.
enum FeedAddress {
    static func url(_ value: String) -> URL? {
        var value = value.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined()
        if value.lowercased().hasPrefix("feed:") {
            value = String(value.dropFirst(5))
            if value.hasPrefix("//") { value = "http:" + value }
        }
        guard !value.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains($0) }),
              var parts = URLComponents(string: value), let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil else { return nil }
        parts.scheme = scheme; parts.host = host.lowercased(); parts.fragment = nil
        return parts.url
    }
}

enum JSONFeedFormat {
    static func document(_ data: Data) -> [String: Any]? {
        guard data.count <= 8_000_000, let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = document["version"] as? String,
              ["https://jsonfeed.org/version/1", "https://jsonfeed.org/version/1.1"].contains(version),
              document["title"] is String, document["items"] is [[String: Any]] else { return nil }
        return document
    }
}
