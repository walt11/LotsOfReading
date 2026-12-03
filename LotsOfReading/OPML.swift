import Foundation
import UniformTypeIdentifiers

struct OPMLFeed: Identifiable, Hashable {
    var id: String { url }
    let title: String
    let url: String
    let folder: String?
}
enum ImportError: LocalizedError {
    case invalid, empty, tooLarge
    var errorDescription: String? {
        switch self { case .invalid: return "This file is not a valid OPML subscription list."; case .empty: return "No valid feed addresses were found in this OPML file."; case .tooLarge: return "Choose an OPML file smaller than 5 MB." }
    }
}
final class OPMLParser: NSObject, XMLParserDelegate {
    private var folders: [String?] = []
    private var feeds: [OPMLFeed] = []
    private var isOPML = false
    private var depth = 0
    static func parse(_ data: Data) throws -> [OPMLFeed] {
        guard data.count <= 5_000_000 else { throw ImportError.tooLarge }
        let delegate = OPMLParser(), parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false; parser.delegate = delegate
        guard parser.parse(), delegate.isOPML else { throw ImportError.invalid }
        var seen = Set<String>()
        let unique = delegate.feeds.filter { seen.insert($0.url).inserted }
        guard !unique.isEmpty else { throw ImportError.empty }; return unique
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        depth += 1
        if depth == 1 { isOPML = name.lowercased() == "opml" }
        guard depth < 100 else { parser.abortParsing(); return }
        guard name.lowercased() == "outline" else { return }
        let title = attributes["title"] ?? attributes["text"] ?? "Feed"
        if let address = attributes["xmlUrl"] ?? attributes["xmlurl"], let url = try? NewsStore.validFeedURL(address) {
            feeds.append(OPMLFeed(title: title, url: url, folder: folders.compactMap { $0 }.last))
            folders.append(nil)
        } else { folders.append(title.isEmpty ? nil : title) }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name.lowercased() == "outline", !folders.isEmpty { folders.removeLast() }; depth -= 1
    }
}
