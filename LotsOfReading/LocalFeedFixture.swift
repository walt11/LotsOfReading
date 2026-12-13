#if DEBUG
import Foundation

/// Deterministic feed transport used only by isolated local-account UI tests.
final class LocalFeedFixture: URLProtocol {
    static var client: LocalFeedClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LocalFeedFixture.self]
        return LocalFeedClient(session: URLSession(configuration: config))
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if request.url?.absoluteString == "https://feeds.example.test/shared.json" {
            let json = #"{"version":"https://jsonfeed.org/version/1.1","title":"Shared highlights","items":[{"id":"shared-one","title":"An article from a shared feed","content_html":"<h2>Shared articles, in your reader</h2><p>Your subscriptions can start from a link in another app.</p>","date_published":"2026-12-06T10:00:00Z"}]}"#
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/feed+json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(json.utf8)); client?.urlProtocolDidFinishLoading(self); return
        }
        guard request.url?.absoluteString == "https://feeds.example.test/rss" else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
        }
        let rss = """
        <rss version="2.0"><channel><title>The Daily Reader</title><link>https://feeds.example.test</link>
        <item><guid isPermaLink="false">one</guid><title>A quiet morning, a good story</title><pubDate>Thu, 03 Dec 2026 09:00:00 GMT</pubDate><description><![CDATA[<p>A local library keeps your favorite publications together, ready whenever you have a moment to read.</p><h2>Your reading, on your terms</h2><p>No account to sign into. Just the feeds you choose, a comfortable place to read, and your own collection of saved stories.</p>]]></description></item>
        <item><guid isPermaLink="false">two</guid><title>Make room for what interests you</title><pubDate>Thu, 03 Dec 2026 08:00:00 GMT</pubDate><description><![CDATA[<p>Follow independent writers, local news, and the ideas that matter to you. Group subscriptions in folders and make this reading space your own.</p>]]></description></item>
        </channel></rss>
        """
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/rss+xml"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(rss.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}
#endif
