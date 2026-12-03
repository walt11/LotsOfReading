import SwiftUI
import WebKit
import AVFoundation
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
    @State private var selection = ""
    @State private var annotations = false
    @State private var textSettings = false
    @State private var speechControls = false
    @State private var website = false
    @State private var progress = 0.0
    @State private var initialProgress = 0.0
    @AppStorage("readerSize") private var size = 19.0
    @AppStorage("readerSerif") private var serif = false
    @AppStorage("markReadOnOpen") private var markReadOnOpen = true
    @ScaledMetric(relativeTo: .body) private var textScale = 1.0
    @StateObject private var speech = ArticleSpeech()
    var id: Int { currentID ?? articleID }
    var article: Article? { store.allArticles.first { $0.id == id } }
    var position: Int { articleIDs.firstIndex(of: id) ?? 0 }
    var canPrevious: Bool { articleIDs.contains(id) && position > 0 }
    var canNext: Bool { articleIDs.contains(id) && position + 1 < articleIDs.count }
    var body: some View {
        Group {
            if let article {
                VStack(spacing: 0) {
                    if loading { ProgressView("Loading full article…").font(.caption).padding(8) }
                    if let loadError { HStack { Text(loadError).font(.caption); Spacer(); Button("Retry") { Task { await load(article) } } }.padding().background(.orange.opacity(0.1)) }
                    ReaderHTML(article: article, html: loadedHTML ?? article.body ?? "", fontSize: size * textScale, dark: colorScheme == .dark, serif: serif, initialProgress: initialProgress, annotations: store.record(id).annotations, progress: $progress, selection: $selection)
                        .id(id)
                        .simultaneousGesture(DragGesture(minimumDistance: 70).onEnded { value in
                            if abs(value.translation.width) > abs(value.translation.height) * 2 {
                                if value.translation.width < 0 && canNext { navigate(1) }
                                if value.translation.width > 0 && canPrevious { navigate(-1) }
                            }
                        })
                    HStack {
                        Button { navigate(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 40) }.disabled(!canPrevious).accessibilityLabel("Previous article").keyboardShortcut(.leftArrow, modifiers: [.command])
                        Spacer()
                        Text(articleIDs.isEmpty ? "\(article.readingMinutes) min read" : "\(position + 1) of \(articleIDs.count) · \(article.readingMinutes) min read").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { navigate(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 40) }.disabled(!canNext).accessibilityLabel("Next article").keyboardShortcut(.rightArrow, modifiers: [.command])
                    }.padding(.horizontal, 8).overlay(alignment: .top) { Divider() }
                }
                .navigationTitle(store.snapshot.feeds.first { $0.id == article.feedId }?.title ?? "Read later")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button { store.change(article, kind: .star, value: !article.starred) } label: { Image(systemName: article.starred ? "star.fill" : "star") }.accessibilityLabel(article.starred ? "Unstar" : "Star")
                        Spacer()
                        Button { store.change(article, kind: .read, value: article.unread) } label: {
                            Image(systemName: article.unread ? "envelope.badge" : "envelope.open")
                        }
                        .accessibilityLabel(article.unread ? "Mark read" : "Mark unread")
                        .accessibilityValue(article.unread ? "Unread" : "Read")
                        Spacer()
                        Button { store.toggleSaved(article) } label: { Image(systemName: store.record(id).saved ? "bookmark.fill" : "bookmark") }.accessibilityLabel(store.record(id).saved ? "Remove from read later" : "Save for later")
                        Spacer()
                        if let url = WebContent.validURL(article.url) { ShareLink(item: url) }
                        Spacer()
                        Menu {
                            Picker("Article source", selection: $mode) { ForEach(ReaderMode.allCases) { Text($0.title).tag($0) } }
                            Button("Remember source for this feed", systemImage: "checkmark") { var options = store.options(article.feedId); options.mode = mode; store.setOptions(options, feedID: article.feedId) }.disabled(article.feedId < 0)
                            Button("Text & reading", systemImage: "textformat.size") { textSettings = true }
                            Button("Highlights & notes", systemImage: "highlighter") { annotations = true }
                            Button("Open original", systemImage: "safari") { website = true }.disabled(WebContent.validURL(article.url) == nil)
                            if let url = WebContent.validURL(article.enclosureLink), article.enclosureMime?.hasPrefix("audio/") == true { Link("Listen to episode", destination: url) }
                        } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Article options")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { speechControls = true } label: { Image(systemName: speech.speaking ? "speaker.wave.2.fill" : "speaker.wave.2") }.accessibilityLabel("Read aloud")
                    }
                }
                .task(id: id) {
                    owner = store.contextID
                    initialProgress = store.record(id).progress; progress = initialProgress; selection = ""
                    mode = article.feedId < 0 ? .fullText : store.options(article.feedId).mode
                    store.opened(article)
                    if markReadOnOpen && article.unread { store.change(article, kind: .read, value: true) }
                    await load(article)
                }
                .onChange(of: mode) { _, _ in Task { await load(article) } }
                .sheet(isPresented: $annotations) { AnnotationView(article: article, selectedText: selection) }
                .sheet(isPresented: $website) { if let url = WebContent.validURL(article.url) { SafariView(url: url) } }
                .sheet(isPresented: $speechControls) {
                    SpeechControls(speech: speech, title: article.headline, text: (loadedHTML ?? article.body ?? "").plainText, remaining: Array(articleIDs.dropFirst(position + 1)).compactMap { nextID in store.allArticles.first { $0.id == nextID } })
                        .presentationDetents([.medium, .large])
                }
            } else { ContentUnavailableView("Article unavailable", systemImage: "doc") }
        }
        .themedScreen()
        .onDisappear { if owner == store.contextID { store.saveProgress(id, progress: progress) }; speech.stop() }
        .onChange(of: scenePhase) { _, phase in if phase == .background && owner == store.contextID { store.saveProgress(id, progress: progress) } }
        .sheet(isPresented: $textSettings) { NavigationStack { ReadingSettingsView().toolbar { Button("Done") { textSettings = false } } } }
    }
    private func navigate(_ offset: Int) {
        guard articleIDs.indices.contains(position + offset) else { return }
        store.saveProgress(id, progress: progress); speech.stop(); loadedHTML = nil; loadError = nil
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
    let dark: Bool
    var serif = false
    var initialProgress = 0.0
    var annotations: [Annotation] = []
    @Binding var progress: Double
    @Binding var selection: String
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(OfflineImageHandler(), forURLScheme: "lor-image")
        configuration.userContentController.add(context.coordinator, name: "selection")
        configuration.userContentController.addUserScript(WKUserScript(source: "document.addEventListener('selectionchange', function(){window.webkit.messageHandlers.selection.postMessage(window.getSelection().toString());});", injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator; view.scrollView.delegate = context.coordinator
        view.isOpaque = false; return view
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "selection")
        view.navigationDelegate = nil; view.scrollView.delegate = nil
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        let key = "\(article.id)-\(html.hashValue)-\(fontSize)-\(dark)-\(serif)-\(theme)-\(annotations.hashValue)"
        guard context.coordinator.key != key else { return }
        context.coordinator.restore = context.coordinator.key.isEmpty ? initialProgress : progress
        context.coordinator.key = key; context.coordinator.loading = true
        let palette = (AppTheme(rawValue: theme) ?? .classic).palette
        view.backgroundColor = UIColor(palette.background); view.scrollView.backgroundColor = UIColor(palette.background)
        let title = escape(article.headline)
        let byline = escape([article.author, article.pubDate == nil ? nil : article.date.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · "))
        let document = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: lor-image: data:; style-src 'unsafe-inline'; font-src 'none'; form-action 'none'; base-uri 'none'"><style>:root{color-scheme:\(dark ? "dark" : "light")}body{font-family:\(serif ? "Georgia,serif" : "-apple-system,system-ui");font-size:\(fontSize)px;line-height:1.65;color:\(palette.textHex);background:\(palette.backgroundHex);margin:24px auto;padding:0 24px;max-width:700px;overflow-wrap:anywhere}h1{font-size:1.7em;line-height:1.2;letter-spacing:-.025em}header p{font-size:13px;color:\(palette.secondaryHex);margin-bottom:32px}img{max-width:100%;height:auto;border-radius:8px}a{color:\(palette.accentHex)}pre{overflow:auto}blockquote{border-left:3px solid \(palette.accentHex);margin-left:0;padding-left:18px;color:\(palette.secondaryHex)}table{max-width:100%;display:block;overflow:auto}mark{background:#ffe58a;color:#191919}\((AppTheme(rawValue: theme) ?? .classic).design.css)\(serif ? "body{font-family:Georgia,serif}" : "")</style></head><body><header><h1>\(title)</h1><p>\(byline)</p></header><main>\(html)</main></body></html>
        """
        context.coordinator.baseURL = WebContent.validURL(article.url)
        view.loadHTMLString(document, baseURL: context.coordinator.baseURL)
    }
    func escape(_ text: String) -> String { text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    class Coordinator: NSObject, WKNavigationDelegate, UIScrollViewDelegate, WKScriptMessageHandler {
        var parent: ReaderHTML
        var key = "", baseURL: URL?, restore = 0.0, loading = true
        init(_ parent: ReaderHTML) { self.parent = parent }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) { if let text = message.body as? String { parent.selection = text } }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !loading else { return }
            let height = scrollView.contentSize.height - scrollView.bounds.height
            parent.progress = height > 0 ? min(1, max(0, scrollView.contentOffset.y / height)) : 1
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let quotes = parent.annotations.map(\.quote).filter { !$0.isEmpty }
            let json = String(data: (try? JSONEncoder().encode(quotes)) ?? Data("[]".utf8), encoding: .utf8) ?? "[]"
            webView.evaluateJavaScript("""
            (function(){ var quotes=\(json); quotes.forEach(function(q){ var walker=document.createTreeWalker(document.querySelector('main'),NodeFilter.SHOW_TEXT); var nodes=[],n; while(n=walker.nextNode())nodes.push(n); nodes.forEach(function(node){var i=node.textContent.indexOf(q); if(i>=0 && node.parentNode.tagName!=='MARK'){var range=document.createRange();range.setStart(node,i);range.setEnd(node,i+q.length);var mark=document.createElement('mark');range.surroundContents(mark);}});}); })();
            """) { _, _ in
                let height = max(0, webView.scrollView.contentSize.height - webView.scrollView.bounds.height)
                webView.scrollView.setContentOffset(CGPoint(x: 0, y: height * self.restore), animated: false)
                self.loading = false
            }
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
@MainActor final class ArticleSpeech: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var speaking = false
    @Published var paused = false
    @Published var title = ""
    private let synthesizer = AVSpeechSynthesizer()
    private var titles: [ObjectIdentifier: String] = [:]
    override init() { super.init(); synthesizer.delegate = self }
    func play(title: String, text: String, queue: [Article] = []) {
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let items = [(title, text)] + queue.map { ($0.headline, $0.summary) }
        for item in items {
            let utterance = AVSpeechUtterance(string: item.0 + ". " + item.1)
            let speed = UserDefaults.standard.object(forKey: "speechRate") as? Double ?? 1
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
            if let voice = UserDefaults.standard.string(forKey: "speechVoice"), !voice.isEmpty { utterance.voice = AVSpeechSynthesisVoice(identifier: voice) }
            titles[ObjectIdentifier(utterance)] = item.0
            synthesizer.speak(utterance)
        }
        self.title = title; speaking = true
    }
    func pauseResume() { if paused { synthesizer.continueSpeaking() } else { synthesizer.pauseSpeaking(at: .word) }; paused.toggle() }
    func stop() { synthesizer.stopSpeaking(at: .immediate); titles = [:]; speaking = false; paused = false; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in if let title = self.titles[ObjectIdentifier(utterance)] { self.title = title } }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.titles.removeValue(forKey: ObjectIdentifier(utterance)); self.speaking = !self.titles.isEmpty }
    }
}
struct SpeechControls: View {
    @ObservedObject var speech: ArticleSpeech
    let title: String
    let text: String
    let remaining: [Article]
    @Environment(\.dismiss) private var dismiss
    @AppStorage("speechRate") private var rate = 1.0
    @AppStorage("speechVoice") private var voice = ""
    @State private var queue = false
    var body: some View {
        NavigationStack {
            Form {
                Section { Text(speech.speaking ? speech.title : title).font(.headline)
                    if speech.speaking {
                        Button(speech.paused ? "Resume" : "Pause", systemImage: speech.paused ? "play.fill" : "pause.fill") { speech.pauseResume() }
                        Button("Stop", systemImage: "stop.fill") { speech.stop() }
                    } else { Button("Play", systemImage: "play.fill") { speech.play(title: title, text: text, queue: queue ? remaining : []) } }
                }.themedRows()
                Section {
                    LabeledContent("Speed", value: String(format: "%.1f×", rate)); Slider(value: $rate, in: 0.6...1.6, step: 0.1)
                    Picker("Voice", selection: $voice) { Text("System voice").tag(""); ForEach(AVSpeechSynthesisVoice.speechVoices().sorted { $0.name < $1.name }, id: \.identifier) { Text("\($0.name) · \($0.language)").tag($0.identifier) } }
                    Toggle("Continue through remaining articles", isOn: $queue).disabled(remaining.isEmpty)
                } footer: { Text("Voice and speed changes apply the next time playback starts.") }.themedRows()
            }.themedScreen().navigationTitle("Read aloud").toolbar { Button("Done") { dismiss() } }
        }
    }
}
struct AnnotationView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    let article: Article
    let selectedText: String
    @State private var quote = ""
    @State private var note = ""
    @State private var tags = ""
    @State private var composing = true
    @FocusState private var editing: Bool
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DisclosureGroup("Add highlight or note", isExpanded: $composing) {
                        TextField("Highlighted passage", text: $quote, axis: .vertical).lineLimit(2...6).focused($editing)
                        TextField("Add a note", text: $note, axis: .vertical).lineLimit(2...6).focused($editing)
                        Button("Save highlight or note") { store.addAnnotation(Annotation(quote: quote, note: note), article: article); quote = ""; note = ""; editing = false; composing = false }.disabled(quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: { Text("New annotation") } footer: { Text("Select text in the article before opening this page to capture a passage. Notes and highlights are stored on this device.") }.themedRows()
                Section("Tags") {
                    TextField("Comma-separated tags", text: $tags)
                    Button("Save tags") { store.editLocal { value in var record = value.records[article.id] ?? ReadingRecord(); record.tags = Array(Set(tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted(); value.records[article.id] = record } }
                }.themedRows()
                Section("Saved annotations") {
                    ForEach(store.record(article.id).annotations) { annotation in
                        VStack(alignment: .leading, spacing: 8) { if !annotation.quote.isEmpty { Text(annotation.quote).padding(8).background(.yellow.opacity(0.2)) }; if !annotation.note.isEmpty { Text(annotation.note) } }
                            .swipeActions { Button("Delete", role: .destructive) { store.editLocal { $0.records[article.id]?.annotations.removeAll { $0.id == annotation.id } } } }
                    }
                    ShareLink("Export annotations", item: store.annotationExport).disabled(store.record(article.id).annotations.isEmpty)
                }.themedRows()
            }.themedScreen().navigationTitle("Highlights & notes").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } }
            .onAppear { quote = selectedText; tags = store.record(article.id).tags.joined(separator: ", "); composing = !selectedText.isEmpty || store.record(article.id).annotations.isEmpty }
        }
    }
}
