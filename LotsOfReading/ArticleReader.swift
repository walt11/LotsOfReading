import SwiftUI
import WebKit
import SafariServices

struct ArticleReader: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    let articleID: Int
    var articleIDs: [Int] = []
    @State private var currentID: Int?
    @State private var owner = ""
    @State private var mode: ReaderMode = .feed
    @State private var loadedHTML: String?
    @State private var loadError: String?
    @State private var loading = false
    @State private var showTags = false
    @State private var textSettings = false
    @State private var website = false
    @State private var controlsHeight: CGFloat = 70
    @State private var progress = 0.0
    @State private var initialProgress = 0.0
    @AppStorage("readerSize") private var size = 19.0
    @AppStorage("readerSerif") private var serif = false
    @AppStorage("markReadOnOpen") private var markReadOnOpen = true
    @ScaledMetric(relativeTo: .body) private var textScale = 1.0
    var id: Int { currentID ?? articleID }
    var article: Article? { store.allArticles.first { $0.id == id } }
    var position: Int { articleIDs.firstIndex(of: id) ?? 0 }
    var canPrevious: Bool { articleIDs.contains(id) && position > 0 }
    var canNext: Bool { articleIDs.contains(id) && position + 1 < articleIDs.count }
    var body: some View {
        Group {
            if let article {
                GeometryReader { geometry in
                    VStack(spacing: 0) {
                        if loading { ProgressView("Loading full article…").font(.caption).padding(8) }
                        if let loadError { HStack { Text(loadError).font(.caption); Spacer(); Button("Retry") { Task { await load(article) } } }.padding().background(.orange.opacity(0.1)) }
                        ReaderHTML(article: article, html: loadedHTML ?? article.body ?? "", fontSize: size * textScale, dark: colorScheme == .dark, serif: serif, initialProgress: initialProgress, bottomInset: controlsHeight + geometry.safeAreaInsets.bottom + 16, progress: $progress)
                            .id(id)
                            .ignoresSafeArea(.container, edges: .bottom)
                            .simultaneousGesture(DragGesture(minimumDistance: 70, coordinateSpace: .global).onEnded { value in
                                if value.startLocation.x > geometry.frame(in: .global).minX + 24 && abs(value.translation.width) > abs(value.translation.height) * 2 {
                                    if value.translation.width < 0 && canNext { navigate(1) }
                                    if value.translation.width > 0 && canPrevious { navigate(-1) }
                                }
                            })
                    }
                    .overlay(alignment: .bottom) {
                        articleControls(article)
                            .background {
                                GeometryReader { controls in
                                    Color.clear.preference(key: ReaderControlsHeightKey.self, value: controls.size.height)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                }
                .onPreferenceChange(ReaderControlsHeightKey.self) { controlsHeight = $0 }
                .navigationTitle(store.snapshot.feeds.first { $0.id == article.feedId }?.title ?? "Read later")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Picker("Article source", selection: $mode) { ForEach(ReaderMode.allCases) { Text($0.title).tag($0) } }
                            Button("Remember source for this feed", systemImage: "checkmark") { var options = store.options(article.feedId); options.mode = mode; store.setOptions(options, feedID: article.feedId) }.disabled(article.feedId < 0)
                            Button("Text & reading", systemImage: "textformat.size") { textSettings = true }
                            Button("Tags", systemImage: "tag") { showTags = true }
                            Button("Open original", systemImage: "safari") { website = true }.disabled(WebContent.validURL(article.url) == nil)
                        } label: { Image(systemName: "ellipsis.circle").foregroundStyle(.tint) }.accessibilityLabel("Article options")
                    }
                }
                .task(id: id) {
                    owner = store.contextID
                    initialProgress = store.record(id).progress; progress = initialProgress
                    mode = article.feedId < 0 ? .fullText : store.options(article.feedId).mode
                    store.opened(article)
                    if markReadOnOpen && article.unread { store.change(article, kind: .read, value: true) }
                    await load(article)
                }
                .onChange(of: mode) { _, _ in Task { await load(article) } }
                .sheet(isPresented: $showTags) { ArticleTagsView(article: article) }
                .sheet(isPresented: $website) { if let url = WebContent.validURL(article.url) { SafariView(url: url) } }
            } else { ContentUnavailableView("Article unavailable", systemImage: "doc") }
        }
        .themedScreen()
        .toolbar(.hidden, for: .bottomBar)
        .onDisappear { if owner == store.contextID { store.saveProgress(id, progress: progress) } }
        .onChange(of: scenePhase) { _, phase in if phase == .background && owner == store.contextID { store.saveProgress(id, progress: progress) } }
        .sheet(isPresented: $textSettings) { NavigationStack { ReadingSettingsView().toolbar { Button("Done") { textSettings = false } } } }
    }
    private func articleControls(_ article: Article) -> some View {
        FloatingControlCapsule {
            VStack(spacing: 0) {
                Text(articleIDs.isEmpty ? "\(article.readingMinutes) min read" : "\(position + 1) of \(articleIDs.count) · \(article.readingMinutes) min read")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                HStack(spacing: 0) {
                    Button { navigate(-1) } label: { controlIcon("chevron.left") }
                        .disabled(!canPrevious)
                        .accessibilityLabel("Previous article")
                        .keyboardShortcut(.leftArrow, modifiers: [.command])
                    Spacer(minLength: 0)
                    Button { store.change(article, kind: .star, value: !article.starred) } label: {
                        controlIcon(article.starred ? "star.fill" : "star")
                    }.accessibilityLabel(article.starred ? "Unstar" : "Star")
                    Spacer(minLength: 0)
                    Button { store.change(article, kind: .read, value: article.unread) } label: {
                        controlIcon(article.unread ? "envelope.badge" : "envelope.open")
                    }
                    .accessibilityLabel(article.unread ? "Mark read" : "Mark unread")
                    .accessibilityValue(article.unread ? "Unread" : "Read")
                    Spacer(minLength: 0)
                    Button { store.toggleSaved(article) } label: {
                        controlIcon(store.record(id).saved ? "bookmark.fill" : "bookmark")
                    }.accessibilityLabel(store.record(id).saved ? "Remove from read later" : "Save for later")
                    if let url = WebContent.validURL(article.url) {
                        Spacer(minLength: 0)
                        ShareLink(item: url) { controlIcon("square.and.arrow.up") }
                            .accessibilityLabel("Share article")
                    }
                    Spacer(minLength: 0)
                    Button { navigate(1) } label: { controlIcon("chevron.right") }
                        .disabled(!canNext)
                        .accessibilityLabel("Next article")
                        .keyboardShortcut(.rightArrow, modifiers: [.command])
                }
                .padding(.horizontal, 8)
            }
        }
        .frame(maxWidth: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
    private func controlIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 20))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
    private func navigate(_ offset: Int) {
        guard articleIDs.indices.contains(position + offset) else { return }
        store.saveProgress(id, progress: progress); loadedHTML = nil; loadError = nil
        currentID = articleIDs[position + offset]
    }
    private func load(_ article: Article) async {
        let requestID = article.id, owner = store.contextID, requestedMode = mode
        loadError = nil; loading = mode == .fullText
        if mode == .website { website = true }
        do {
            let html: String
            if mode == .fullText { html = try await OfflineCache.shared.fullText(article, account: owner).html }
            else { html = try await OfflineCache.shared.sanitized(article.body ?? "<p>No article content provided.</p>", url: WebContent.validURL(article.url)) }
            let rendered = await OfflineCache.shared.offlineHTML(html, account: owner)
            guard requestID == id, owner == store.contextID, requestedMode == mode, !Task.isCancelled else { return }
            loadedHTML = rendered; loading = false
        } catch {
            guard requestID == id, owner == store.contextID, requestedMode == mode, !Task.isCancelled else { return }
            loadError = error.localizedDescription; loading = false
            loadedHTML = try? await OfflineCache.shared.sanitized(article.body ?? "", url: WebContent.validURL(article.url))
        }
    }
}
private struct ReaderControlsHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 70
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) { }
}
struct ReaderHTML: UIViewRepresentable {
    let article: Article
    let html: String
    let fontSize: Double
    @AppStorage("appTheme") private var theme = AppTheme.classic.rawValue
    @AppStorage("accentColorHex") private var accent = AppAccent.defaultHex
    let dark: Bool
    var serif = false
    var initialProgress = 0.0
    var bottomInset: CGFloat = 0
    @Binding var progress: Double
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(OfflineImageHandler(), forURLScheme: "lor-image")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator; view.scrollView.delegate = context.coordinator
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.isOpaque = false; return view
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.navigationDelegate = nil; view.scrollView.delegate = nil
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        // Keep the article behind the controls while allowing its final lines to scroll above them.
        if view.scrollView.contentInset.bottom != bottomInset {
            view.scrollView.contentInset.bottom = bottomInset
            view.scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
        }
        let accentHex = AppAccent.normalizedHex(accent)
        let key = "\(article.id)-\(html.hashValue)-\(fontSize)-\(dark)-\(serif)-\(theme)-\(accentHex)"
        guard context.coordinator.key != key else { return }
        context.coordinator.restore = context.coordinator.key.isEmpty ? initialProgress : progress
        context.coordinator.key = key; context.coordinator.loading = true
        let palette = (AppTheme(rawValue: theme) ?? .classic).palette
        view.backgroundColor = UIColor(palette.background); view.scrollView.backgroundColor = UIColor(palette.background)
        let title = escape(article.headline)
        let byline = escape([article.author, article.pubDate == nil ? nil : article.date.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · "))
        let document = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: lor-image: data:; style-src 'unsafe-inline'; font-src 'none'; form-action 'none'; base-uri 'none'"><style>:root{color-scheme:\(dark ? "dark" : "light")}body{font-family:\(serif ? "Georgia,serif" : "-apple-system,system-ui");font-size:\(fontSize)px;line-height:1.65;color:\(palette.textHex);background:\(palette.backgroundHex);margin:24px auto;padding:0 24px;max-width:700px;overflow-wrap:anywhere}h1{font-size:1.7em;line-height:1.2;letter-spacing:-.025em}header p{font-size:13px;color:\(palette.secondaryHex);margin-bottom:32px}img{max-width:100%;height:auto;border-radius:8px}a{color:\(accentHex)}pre{overflow:auto}blockquote{border-left:3px solid \(accentHex);margin-left:0;padding-left:18px;color:\(palette.secondaryHex)}table{max-width:100%;display:block;overflow:auto}\((AppTheme(rawValue: theme) ?? .classic).design.css)\(serif ? "body{font-family:Georgia,serif}" : "")</style></head><body><header><h1>\(title)</h1><p>\(byline)</p></header><main>\(html)</main></body></html>
        """
        context.coordinator.baseURL = WebContent.validURL(article.url)
        view.loadHTMLString(document, baseURL: context.coordinator.baseURL)
    }
    func escape(_ text: String) -> String { text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    class Coordinator: NSObject, WKNavigationDelegate, UIScrollViewDelegate {
        var parent: ReaderHTML
        var key = "", baseURL: URL?, restore = 0.0, loading = true
        init(_ parent: ReaderHTML) { self.parent = parent }
        private func scrollableHeight(_ scrollView: UIScrollView) -> CGFloat {
            max(0, scrollView.contentSize.height + scrollView.adjustedContentInset.top + scrollView.adjustedContentInset.bottom - scrollView.bounds.height)
        }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !loading else { return }
            let height = scrollableHeight(scrollView)
            parent.progress = height > 0 ? min(1, max(0, (scrollView.contentOffset.y + scrollView.adjustedContentInset.top) / height)) : 1
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let height = scrollableHeight(webView.scrollView)
            webView.scrollView.setContentOffset(CGPoint(x: 0, y: height * restore - webView.scrollView.adjustedContentInset.top), animated: false)
            loading = false
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated {
                if let url = navigationAction.request.url, WebContent.validURL(url.absoluteString) != nil { UIApplication.shared.open(url) }
                decisionHandler(.cancel)
            } else {
                let requested = navigationAction.request.url?.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let base = baseURL?.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                decisionHandler(navigationAction.request.url?.scheme == "about" || (base != nil && requested == base) ? .allow : .cancel)
            }
        }
    }
}
struct ArticleTagsView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    let article: Article
    @State private var tags = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Comma-separated tags", text: $tags)
                } footer: {
                    Text("Separate tags with commas. Use tags to find articles in saved searches.")
                }.themedRows()
            }
            .themedScreen()
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.editLocal { value in
                            var record = value.records[article.id] ?? ReadingRecord()
                            record.tags = Array(Set(tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
                            value.records[article.id] = record
                        }
                        dismiss()
                    }.accessibilityLabel("Save tags")
                }
            }
            .onAppear { tags = store.record(article.id).tags.joined(separator: ", ") }
        }
    }
}
