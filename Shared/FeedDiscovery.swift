import Foundation

struct DiscoveredFeed: Identifiable, Hashable {
    var id: String { url.absoluteString }
    let title: String
    let url: URL
}
enum DiscoveryError: LocalizedError {
    case invalidURL, noFeeds
    var errorDescription: String? { self == .invalidURL ? "Enter a valid HTTP or HTTPS website address." : "No RSS or Atom feeds were found on that page. Try the direct feed address." }
}
enum FeedDiscovery {
    static func discover(_ value: String) async throws -> [DiscoveredFeed] {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)), ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil, url.user == nil, url.password == nil else { throw DiscoveryError.invalidURL }
        var request = URLRequest(url: url); request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard data.count < 8_000_000, let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { throw DiscoveryError.noFeeds }
        let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let base = response.url ?? url
        let result = parse(html, base: base)
        guard !result.isEmpty else { throw DiscoveryError.noFeeds }; return result
    }
    static func parse(_ html: String, base: URL) -> [DiscoveredFeed] {
        if html.range(of: #"<(rss|feed|rdf:RDF)(\s|>)"#, options: [.regularExpression, .caseInsensitive]) != nil { return [DiscoveredFeed(title: base.host ?? "Feed", url: base)] }
        guard let links = try? NSRegularExpression(pattern: #"<link\b[^>]*>"#, options: .caseInsensitive), let attributes = try? NSRegularExpression(pattern: #"([a-zA-Z-]+)\s*=\s*["']([^"']+)["']"#) else { return [] }
        let ns = html as NSString
        var feeds: [DiscoveredFeed] = [], seen = Set<String>()
        for match in links.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range) as NSString
            var attrs: [String: String] = [:]
            for item in attributes.matches(in: tag as String, range: NSRange(location: 0, length: tag.length)) { attrs[tag.substring(with: item.range(at: 1)).lowercased()] = tag.substring(with: item.range(at: 2)).replacingOccurrences(of: "&amp;", with: "&") }
            guard ["application/rss+xml", "application/atom+xml", "application/rdf+xml"].contains(attrs["type"]?.lowercased() ?? ""), let href = attrs["href"], let url = URL(string: href, relativeTo: base)?.absoluteURL, ["http", "https"].contains(url.scheme ?? ""), url.user == nil, url.password == nil, seen.insert(url.absoluteString).inserted else { continue }
            feeds.append(DiscoveredFeed(title: attrs["title"] ?? url.absoluteString, url: url))
        }
        return feeds
    }
}
