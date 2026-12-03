import Foundation
import JavaScriptCore
import CryptoKit
import UIKit
import SwiftUI
import WebKit

enum ContentError: LocalizedError {
    case unavailable, tooLarge, invalidURL
    var errorDescription: String? {
        switch self {
        case .unavailable: return "A readable article could not be extracted. You can still read the feed text or open the original website."
        case .tooLarge: return "This download is too large to save offline."
        case .invalidURL: return "This article does not have a valid web address."
        }
    }
}
struct ExtractedArticle: Codable {
    var title: String
    var html: String
    var author: String?
    var url: URL
}
enum WebContent {
    static func validURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }
    static func fetch(_ url: URL, wifiOnly: Bool = false, limit: Int = 8_000_000) async throws -> (Data, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.allowsCellularAccess = !wifiOnly
        configuration.allowsExpensiveNetworkAccess = !wifiOnly
        configuration.timeoutIntervalForRequest = 25
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url); request.setValue("LotsOfReading/1.0 (RSS Reader)", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw ContentError.unavailable }
        guard response.expectedContentLength <= limit else { throw ContentError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            if data.count >= limit { throw ContentError.tooLarge }
            data.append(byte)
            if data.count % 65536 == 0 { try Task.checkCancellation() }
        }
        return (data, response)
    }
    static func text(_ data: Data, response: URLResponse) -> String {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }
}

/// Mozilla Readability runs in a standalone JS context. No website scripts or network APIs run here.
enum ArticleExtractor {
    static func normalized(_ html: String) throws -> String {
        guard let pointer = html.utf8CString.withUnsafeBufferPointer({ LORNormalizeHTML($0.baseAddress, Int32($0.count - 1)) }) else { throw ContentError.unavailable }
        defer { LORFreeHTML(pointer) }
        return String(cString: pointer)
    }
    static func context() throws -> JSContext {
        guard let context = JSContext() else { throw ContentError.unavailable }
        let resolve: @convention(block) (String, String) -> String = { raw, base in
            URL(string: raw, relativeTo: URL(string: base))?.absoluteURL.absoluteString ?? raw
        }
        context.setObject(resolve, forKeyedSubscript: "resolveURL" as NSString)
        context.evaluateScript("function URL(raw, base) { this.href = resolveURL(raw, base || ''); }")
        for resource in ["JSDOMParser", "Readability"] {
            guard let url = Bundle.main.url(forResource: resource, withExtension: "js") else { throw ContentError.unavailable }
            context.evaluateScript(try String(contentsOf: url))
        }
        return context
    }
    static func extract(html: String, url: URL) throws -> ExtractedArticle {
        let context = try context()
        context.setObject(try normalized(html), forKeyedSubscript: "sourceHTML" as NSString)
        context.setObject(url.absoluteString, forKeyedSubscript: "sourceURL" as NSString)
        let value = context.evaluateScript("""
        (function() {
          var doc = new JSDOMParser().parse(sourceHTML, sourceURL);
          var result = new Readability(doc, {maxElemsToParse: 50000, charThreshold: 120}).parse();
          if (!result || !result.content || result.textContent.trim().length < 80) return null;
          return {title: result.title || '', html: result.content, author: result.byline || null};
        })()
        """)
        guard context.exception == nil, let result = value?.toDictionary(), let content = result["html"] as? String else { throw ContentError.unavailable }
        return ExtractedArticle(title: result["title"] as? String ?? url.host ?? "Article", html: try sanitize(content, url: url), author: result["author"] as? String, url: url)
    }
    static func sanitize(_ html: String, url: URL?) throws -> String {
        let context = try context()
        context.setObject(try normalized(html), forKeyedSubscript: "sourceHTML" as NSString)
        context.setObject(url?.absoluteString ?? "https://localhost/", forKeyedSubscript: "sourceURL" as NSString)
        let result = context.evaluateScript("""
        (function() {
          var doc = new JSDOMParser().parse(sourceHTML, sourceURL);
          var allowed = ['A','P','DIV','SPAN','H1','H2','H3','H4','H5','H6','UL','OL','LI','BLOCKQUOTE','PRE','CODE','STRONG','B','EM','I','BR','HR','FIGURE','FIGCAPTION','IMG','TABLE','THEAD','TBODY','TR','TH','TD','SUP','SUB','SMALL','SECTION','ARTICLE'];
          function clean(node) {
            Array.from(node.childNodes || []).forEach(function(child) {
              if (child.nodeType !== 1) return;
              if (allowed.indexOf(child.tagName) < 0) { node.removeChild(child); return; }
              var lazy = child.getAttribute('data-src') || child.getAttribute('data-original');
              Array.from(child.attributes || []).forEach(function(attr) {
                if (['href','src','alt','title','colspan','rowspan'].indexOf(attr.name.toLowerCase()) < 0) child.removeAttribute(attr.name);
              });
              if (child.tagName === 'IMG' && lazy) child.setAttribute('src', lazy);
              ['href','src'].forEach(function(name) {
                var raw = child.getAttribute(name);
                if (!raw) return;
                var resolved = resolveURL(raw, sourceURL);
                if (/^https?:\\/\\//i.test(resolved)) child.setAttribute(name, resolved);
                else child.removeAttribute(name);
              });
              clean(child);
            });
          }
          clean(doc.body); return doc.body.innerHTML;
        })()
        """)
        guard context.exception == nil, let result = result?.toString() else { throw ContentError.unavailable }
        return result
    }
}

actor OfflineCache {
    static let shared = OfflineCache()
    nonisolated static var root: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("ReaderDownloads", isDirectory: true) }
    nonisolated static func hash(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }
    nonisolated static func assetFile(_ url: URL, account: String) -> URL { root.appendingPathComponent(account).appendingPathComponent("images").appendingPathComponent(hash(url.absoluteString)) }
    private func articleFile(_ article: Article, account: String) -> URL { Self.root.appendingPathComponent(account).appendingPathComponent("articles").appendingPathComponent("\(article.id).json") }
    func extracted(_ article: Article, account: String) -> ExtractedArticle? {
        guard let data = try? Data(contentsOf: articleFile(article, account: account)), let cached = try? JSONDecoder().decode(ExtractedArticle.self, from: data), cached.url.absoluteString == article.url else { return nil }
        return cached
    }
    func fullText(_ article: Article, account: String, wifiOnly: Bool = false) async throws -> ExtractedArticle {
        if let result = extracted(article, account: account) { return result }
        guard let url = WebContent.validURL(article.url) else { throw ContentError.invalidURL }
        let (data, response) = try await WebContent.fetch(url, wifiOnly: wifiOnly)
        let finalURL = response.url ?? url
        var result = try ArticleExtractor.extract(html: WebContent.text(data, response: response), url: finalURL)
        result.url = url
        try Task.checkCancellation()
        try write(JSONEncoder().encode(result), to: articleFile(article, account: account))
        cleanup()
        return result
    }
    func sanitized(_ html: String, url: URL?) throws -> String { try ArticleExtractor.sanitize(html, url: url) }
    func image(_ url: URL, account: String, download: Bool = true, wifiOnly: Bool = false) async throws -> Data {
        let file = Self.assetFile(url, account: account)
        if let data = try? Data(contentsOf: file) { return data }
        guard download else { throw ContentError.unavailable }
        let (data, _) = try await WebContent.fetch(url, wifiOnly: wifiOnly, limit: 12_000_000)
        guard UIImage(data: data) != nil else { throw ContentError.unavailable }
        try Task.checkCancellation(); try write(data, to: file); cleanup(); return data
    }
    func prepare(_ article: Article, account: String, fullText: Bool, wifiOnly: Bool, allowHTTPImages: Bool = false) async throws {
        let body: String
        if fullText { body = try await self.fullText(article, account: account, wifiOnly: wifiOnly).html }
        else { body = try ArticleExtractor.sanitize(article.body ?? "", url: article.url.flatMap(URL.init(string:))) }
        var urls = Self.imageURLs(body)
        if let thumbnail = article.thumbnailURL(allowHTTP: allowHTTPImages) { urls.append(thumbnail) }
        var failure: Error?
        for url in Set(urls) {
            try Task.checkCancellation()
            do { _ = try await image(url, account: account, wifiOnly: wifiOnly) } catch { failure = error }
        }
        if let failure { throw failure }
    }
    nonisolated static func imageURLs(_ html: String) -> [URL] {
        guard let regex = try? NSRegularExpression(pattern: #"<img\b[^>]*\bsrc=["']([^"']+)["']"#, options: .caseInsensitive) else { return [] }
        let ns = html as NSString
        return regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { WebContent.validURL(ns.substring(with: $0.range(at: 1)).decodingEntities) }
    }
    func offlineHTML(_ html: String, account: String) -> String {
        var result = html
        for url in Self.imageURLs(html) where FileManager.default.fileExists(atPath: Self.assetFile(url, account: account).path) {
            result = result.replacingOccurrences(of: url.absoluteString.replacingOccurrences(of: "&", with: "&amp;"), with: "lor-image://\(Self.hash(url.absoluteString))/\(account)")
            result = result.replacingOccurrences(of: url.absoluteString, with: "lor-image://\(Self.hash(url.absoluteString))/\(account)")
        }
        return result
    }
    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func usage() -> Int64 { files().reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) } }
    private func files() -> [URL] { (FileManager.default.enumerator(at: Self.root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])?.allObjects as? [URL] ?? []).filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true } }
    func cleanup() {
        let defaults = UserDefaults.standard
        let limit = Int64(defaults.object(forKey: "cacheLimitMB") as? Int ?? 500) * 1_000_000
        let retention = defaults.object(forKey: "cacheRetentionDays") as? Int ?? 30
        let cutoff = Date().addingTimeInterval(-Double(retention) * 86400)
        let entries = files().map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]))) }.sorted { ($0.1?.contentModificationDate ?? .distantPast) < ($1.1?.contentModificationDate ?? .distantPast) }
        var size = entries.reduce(Int64(0)) { $0 + Int64($1.1?.fileSize ?? 0) }
        for (url, values) in entries where size > limit || (values?.contentModificationDate ?? .distantPast) < cutoff {
            if (try? FileManager.default.removeItem(at: url)) != nil { size -= Int64(values?.fileSize ?? 0) }
        }
    }
    func clear(account: String? = nil) { try? FileManager.default.removeItem(at: account.map { Self.root.appendingPathComponent($0) } ?? Self.root) }
}

final class OfflineImageHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, let key = url.host, key.count == 64, key.allSatisfy(\.isHexDigit),
              let account = url.pathComponents.last, account.count == 64, account.allSatisfy(\.isHexDigit),
              let data = try? Data(contentsOf: OfflineCache.root.appendingPathComponent(account).appendingPathComponent("images").appendingPathComponent(key)) else {
            urlSchemeTask.didFailWithError(ContentError.unavailable); return
        }
        urlSchemeTask.didReceive(URLResponse(url: url, mimeType: "image/jpeg", expectedContentLength: data.count, textEncodingName: nil))
        urlSchemeTask.didReceive(data); urlSchemeTask.didFinish()
    }
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) { }
}
struct CachedThumbnail: View {
    let url: URL
    @EnvironmentObject private var store: NewsStore
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { ZStack { Color.secondary.opacity(0.08); Image(systemName: "photo").foregroundStyle(.tertiary) } }
        }.task(id: "\(store.contextID)-\(url)") {
            image = nil
            if let data = try? await OfflineCache.shared.image(url, account: store.contextID), !Task.isCancelled { image = UIImage(data: data) }
        }.accessibilityHidden(true)
    }
}
