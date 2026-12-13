import Foundation
import CryptoKit

struct Feed: Codable, Identifiable, Hashable {
    let id: Int
    var title: String
    var folderId: Int?
    var faviconLink: String?
    var url: String?

    func iconURL(relativeTo server: URL?, allowHTTP: Bool = false) -> URL? {
        guard let link = faviconLink?.trimmingCharacters(in: .whitespacesAndNewlines), !link.isEmpty,
              let icon = URL(string: link.decodingEntities, relativeTo: server)?.absoluteURL,
              (icon.scheme?.lowercased() == "https" || (allowHTTP && icon.scheme?.lowercased() == "http")), icon.host != nil,
              icon.user == nil, icon.password == nil else { return nil }
        return icon
    }
}
struct Folder: Codable, Identifiable, Hashable {
    let id: Int
    var name: String
}
struct Article: Codable, Identifiable, Hashable {
    let id: Int
    let feedId: Int
    var title: String?
    var body: String?
    var url: String?
    var author: String?
    var pubDate: Double?
    var mediaThumbnail: String?
    var enclosureLink: String?
    var enclosureMime: String?
    var unread: Bool
    var starred: Bool
    var lastModified: Double? = nil
    var thumbnailURL: URL? { thumbnailURL(allowHTTP: false) }
    func thumbnailURL(allowHTTP: Bool) -> URL? {
        var candidates = [mediaThumbnail, enclosureMime?.hasPrefix("image/") == true ? enclosureLink : nil].compactMap { $0 }
        if let body, let tags = try? NSRegularExpression(pattern: #"<img\b[^>]*>"#, options: .caseInsensitive),
           let sources = try? NSRegularExpression(pattern: #"(?:^|\s)(?:src|data-src)\s*=\s*["']([^"']+)["']"#, options: .caseInsensitive) {
            let ns = body as NSString
            for tag in tags.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
                let html = ns.substring(with: tag.range) as NSString
                candidates += sources.matches(in: html as String, range: NSRange(location: 0, length: html.length)).map { html.substring(with: $0.range(at: 1)) }
            }
        }
        for candidate in candidates {
            if let result = URL(string: candidate.decodingEntities, relativeTo: url.flatMap(URL.init(string:)))?.absoluteURL,
               result.host != nil, result.user == nil, result.password == nil,
               result.scheme == "https" || (allowHTTP && result.scheme == "http") { return result }
        }
        return nil
    }
    var headline: String { let text = (title ?? "").plainText; return text.isEmpty ? "Untitled article" : text }
    var summary: String { (body ?? "").plainText }
    var date: Date { Date(timeIntervalSince1970: pubDate ?? 0) }
}
extension String {
    var removingInactiveHTML: String {
        replacingOccurrences(of: "<(script|style)\\b[^>]*>[\\s\\S]*?</\\1\\s*>", with: " ", options: [.regularExpression, .caseInsensitive])
    }
    var decodingEntities: String {
        var text = self
        for (entity, value) in ["&amp;": "&", "&ndash;": "–", "&mdash;": "—", "&rsquo;": "’", "&lsquo;": "‘", "&ldquo;": "“", "&rdquo;": "”", "&hellip;": "…", "&apos;": "'", "&nbsp;": " "] { text = text.replacingOccurrences(of: entity, with: value) }
        guard let regex = try? NSRegularExpression(pattern: "&#(x[0-9a-fA-F]+|[0-9]+);") else { return text }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let number = (text as NSString).substring(with: match.range(at: 1))
            let value = number.hasPrefix("x") ? UInt32(number.dropFirst(), radix: 16) : UInt32(number)
            if let value, let scalar = UnicodeScalar(value), let range = Range(match.range, in: text) { text.replaceSubrange(range, with: String(scalar)) }
        }
        return text
    }
    var plainText: String {
        removingInactiveHTML.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .decodingEntities
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
struct Account: Codable {
    var service: String? = nil
    let server: URL
    let username: String
    let password: String
    var isLocal: Bool { service == "local" }
    var displayName: String { isLocal ? "On this device" : username }
    var detail: String { isLocal ? "Local feed reader" : server.host ?? "" }
    static let local = Account(service: "local", server: URL(string: "local://device")!, username: "On this device", password: "")
    var id: String { SHA256.hash(data: Data("\(service ?? "nextcloud")|\(server.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))|\(username)".utf8)).map { String(format: "%02x", $0) }.joined() }
    static func make(server: String, username: String, password: String, service: String = "freshrss") throws -> Account {
        guard let url = URL(string: server.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil,
              !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else { throw NewsError.invalidAccount }
        return Account(service: service, server: url, username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
    }
}
enum NewsError: LocalizedError {
    case invalidAccount, status(Int), badResponse, keychain, unsupportedFolderCreation, invalidFeed, subscriptionRejected(jsonFeed: Bool)
    var errorDescription: String? {
        switch self {
        case .unsupportedFolderCreation: return "FreshRSS creates folders when a feed is assigned to them. Manage empty folders in FreshRSS."
        case .subscriptionRejected(let jsonFeed): return "FreshRSS could not add this feed (HTTP 400). Check that the link still works and that you are not already subscribed." + (jsonFeed ? " If the link works, add it in FreshRSS with the source type JSON Feed, then refresh LotsOfReading. Your FreshRSS version must support JSON feeds." : " Try Find feeds, or add it in FreshRSS to see the server’s detailed error.")
        case .invalidFeed: return "Enter a valid HTTP or HTTPS feed URL without embedded credentials."
        case .invalidAccount: return "Enter an HTTPS server address, username, and API password. Include any installation subfolder."
        case .status(401): return "Sign-in failed. Check your username and app password."
        case .status(404): return "News API was not found. Check the server address and enable API access."
        case .status(let code): return "The server returned HTTP \(code). Try again later."
        case .badResponse: return "The server did not return a valid News response."
        case .keychain: return "The account could not be saved securely."
        }
    }
}
struct Mutation: Codable, Identifiable {
    var id: String { "\(articleId)-\(kind.rawValue)" }
    enum Kind: String, Codable { case read, star }
    let articleId: Int
    let kind: Kind
    let value: Bool
    var revision: UUID? = UUID()
    var route: String { "items/\(articleId)/" + (kind == .read ? (value ? "read" : "unread") : (value ? "star" : "unstar")) }
}
struct Snapshot: Codable {
    var feeds: [Feed] = []
    var folders: [Folder] = []
    var articles: [Article] = []
    var pending: [Mutation] = []
    var lastSync: Date?
    var local: ReaderLibrary? = nil
    var localFeedStates: [Int: LocalFeedState]? = nil
}

extension Snapshot {
    var opml: String {
        func escape(_ value: String) -> String {
            value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "'", with: "&apos;")
        }
        func outline(_ feed: Feed) -> String {
            guard let url = feed.url else { return "" }
            return "<outline type=\"rss\" text=\"\(escape(feed.title))\" title=\"\(escape(feed.title))\" xmlUrl=\"\(escape(url))\"/>"
        }
        var body = feeds.filter { feed in !folders.contains { $0.id == feed.folderId } }.map(outline).joined(separator: "\n")
        for folder in folders {
            body += "<outline text=\"\(escape(folder.name))\">" + feeds.filter { $0.folderId == folder.id }.map(outline).joined(separator: "\n") + "</outline>"
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?><opml version=\"2.0\"><head><title>LotsOfReading subscriptions</title></head><body>" + body + "</body></opml>"
    }
}
