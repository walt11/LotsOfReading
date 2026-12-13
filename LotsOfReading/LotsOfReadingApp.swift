import SwiftUI

@main struct LotsOfReadingApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = NewsStore()
    @AppStorage("appTheme") private var theme = AppTheme.classic.rawValue
    @AppStorage("accentColorHex") private var accent = AppAccent.defaultHex
    init() { ArticleLayout.migrate(); AppTheme.migrate() }
    var body: some Scene {
        WindowGroup {
            Group {
                if let request = store.incomingFeed { IncomingFeedView(request: request).id(request.id) }
                else if store.account != nil || store.demo { LibraryView() } else { LoginView() }
            }
            .environmentObject(store)
            .id(store.contextID)
            .task { AppDelegate.store = store; await store.consumeSharedRequests(); AppDelegate.schedule() }
            .onOpenURL { store.handleURL($0) }
            .alert("Unable to open feed", isPresented: Binding(get: { store.incomingFeedError != nil }, set: { if !$0 { store.incomingFeedError = nil } })) {
                Button("OK") { store.incomingFeedError = nil }
            } message: { Text(store.incomingFeedError ?? "") }
            .tint(AppAccent.color(accent))
            .preferredColorScheme((AppTheme(rawValue: theme) ?? .classic).colorScheme)
        }
    }
}
struct LoginView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    var addingAccount = false
    @State private var service = "local"
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 16) {
                        Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 44)).foregroundStyle(.tint)
                        Text(store.incomingFeed == nil ? "Your news, together." : "Choose where to read.").font(.largeTitle.bold())
                        Text(store.incomingFeed == nil ? "Read your favorite feeds on this device, or connect FreshRSS or Nextcloud News." : "Set up an account to add this feed. Your link will be ready on the next screen.").foregroundStyle(.secondary)
                    }.padding(.vertical, 24).listRowBackground(Color.clear)
                }.themedRows()
                Section {
                    Picker("Account type", selection: $service) { Text("On this device").tag("local"); Text("FreshRSS").tag("freshrss"); Text("Nextcloud News").tag("nextcloud") }
                    if service != "local" {
                    TextField("https://news.example.com", text: $server).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Username", text: $username).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("API / app password", text: $password).textContentType(.password)
                    }
                } header: { Text("Your account") } footer: { Text(service == "local" ? "No server or login needed. Subscribe to RSS, Atom, and JSON feeds or import an OPML file. Your library stays on this device, without cross-device sync." : service == "freshrss" ? "Enable API access in FreshRSS and set an API password in your profile. Enter your installation URL or Google Reader API address." : "Create an app password in Nextcloud → Personal settings → Security.") }
                if let error { Section { Text(error).foregroundStyle(.red) }.themedRows() }
                Section {
                    Button { busy = true; Task { do { if service == "local" { try store.createLocalAccount() } else { try await store.login(server: server, username: username, password: password, service: service) }; if addingAccount { dismiss() } } catch { self.error = error.localizedDescription }; busy = false } } label: {
                        HStack { Spacer(); if busy { ProgressView() } else { Text(service == "local" ? "Start reading" : "Connect").bold() }; Spacer() }
                    }.disabled(busy || (service != "local" && (server.isEmpty || username.isEmpty || password.isEmpty)))
                    if !addingAccount && store.incomingFeed == nil { Button("Explore a demo") { store.startDemo() }.frame(maxWidth: .infinity).disabled(busy) }
                }.themedRows()
            }.themedScreen().navigationTitle(addingAccount ? "Add account" : "LotsOfReading")
                .onChange(of: service) { _, _ in error = nil }
                .toolbar {
                    if addingAccount { Button("Cancel") { dismiss() } }
                    else if store.incomingFeed != nil { Button("Cancel") { store.incomingFeed = nil } }
                }
        }
    }
}
enum NewsSelection: Hashable {
    case all, unread, today, starred, saved, recent, resume, mustRead, shortReads, hidden, search(UUID), feed(Int), folder(Int)
}
struct LibraryView: View {
    @EnvironmentObject private var store: NewsStore
    @State private var selection: NewsSelection? = .unread
    @State private var visibility: NavigationSplitViewVisibility = ProcessInfo.processInfo.arguments.contains("--sidebar") ? .all : .detailOnly
    @State private var settings = false
    @State private var add = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("refreshOnOpening") private var refreshOnOpening = true
    @AppStorage("refreshOnReturn") private var refreshOnReturn = true
    @State private var wasBackgrounded = false
    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(selection: $selection) {
                DesignHeader(title: "LotsOfReading", subtitle: "Your reading desk").listRowBackground(Color.clear).listRowSeparator(.hidden)
                Section {
                    nav("All articles", icon: "newspaper", value: .all, count: store.allArticles.count)
                    nav("Unread", icon: "tray", value: .unread, count: store.allArticles.filter(\.unread).count)
                    nav("Today", icon: "calendar", value: .today, count: store.allArticles.filter { Calendar.current.isDateInToday($0.date) }.count)
                    nav("Starred", icon: "star", value: .starred, count: store.allArticles.filter(\.starred).count)
                }.themedRows()
                Section("Reading") {
                    nav("Read later", icon: "bookmark", value: .saved, count: store.allArticles.filter { store.record($0.id).saved }.count)
                    nav("Continue reading", icon: "book", value: .resume, count: store.allArticles.filter { store.record($0.id).progress > 0 && store.record($0.id).progress < 0.95 }.count)
                    nav("Recently read", icon: "clock", value: .recent, count: store.local.records.values.filter { $0.lastOpened != nil }.count)
                }.themedRows()
                Section("Smart views") {
                    NavigationLink(value: NewsSelection.mustRead) { Label("Must Read", systemImage: "pin") }
                    NavigationLink(value: NewsSelection.shortReads) { Label("Short reads", systemImage: "timer") }
                    ForEach(store.local.searches) { search in NavigationLink(value: NewsSelection.search(search.id)) { Label(search.name, systemImage: "line.3.horizontal.decrease.circle") } }
                    NavigationLink(value: NewsSelection.hidden) { Label("Hidden articles", systemImage: "eye.slash") }
                }.themedRows()
                Section("Subscriptions") {
                    ForEach(store.snapshot.folders) { folder in
                        DisclosureGroup {
                            ForEach(store.snapshot.feeds.filter { $0.folderId == folder.id }) { feed in feedRow(feed) }
                        } label: {
                            NavigationLink(value: NewsSelection.folder(folder.id)) { Label(folder.name, systemImage: "folder") }
                        }
                    }
                    ForEach(store.snapshot.feeds.filter { feed in !store.snapshot.folders.contains { $0.id == feed.folderId } }) { feed in feedRow(feed) }
                }.themedRows()
                Section {
                    if store.demo { Label("Demo · sample articles", systemImage: "sparkles") }
                    if let last = store.snapshot.lastSync { Text("Synced \(last.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary) }
                    if !store.snapshot.pending.isEmpty { Text("\(store.snapshot.pending.count) changes waiting to sync").font(.caption).foregroundStyle(.secondary) }
                }.themedRows()
            }
            .themedScreen()
            .toolbar(removing: .sidebarToggle)
            .navigationTitle("News")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { settings = true } label: { Image(systemName: "gearshape").foregroundStyle(.tint) }.accessibilityLabel("Settings") }
                ToolbarItem(placement: .primaryAction) { Button { add = true } label: { Image(systemName: "plus").foregroundStyle(.tint) }.accessibilityLabel("Add subscription").disabled(store.demo) }
            }
        } detail: {
            ArticleList(selection: selection ?? .unread, showLibrary: {
                withAnimation {
                    if sizeClass == .compact { selection = nil; visibility = .all }
                    else { visibility = visibility == .all ? .detailOnly : .all }
                }
            })
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(isPresented: $add) { AddSubscriptionView() }
        .task { if refreshOnOpening { await store.sync() } }
        .onChange(of: phase) { _, value in
            if value == .background { wasBackgrounded = true; AppDelegate.schedule() }
            if value == .active && wasBackgrounded {
                wasBackgrounded = false
                Task { await store.consumeSharedRequests(); if refreshOnReturn { await store.sync() } }
            }
        }
    }
    func nav(_ title: String, icon: String, value: NewsSelection, count: Int) -> some View {
        NavigationLink(value: value) { HStack { Label(title, systemImage: icon); Spacer(); Text(count.formatted()).foregroundStyle(.secondary).font(.callout.monospacedDigit()) } }.accessibilityIdentifier(title)
    }
    func feedRow(_ feed: Feed) -> some View {
        NavigationLink(value: NewsSelection.feed(feed.id)) {
            HStack(spacing: 10) {
                FeedIcon(feed: feed)
                Text(feed.title)
                Spacer()
                Text(store.snapshot.articles.filter { $0.feedId == feed.id && $0.unread }.count.formatted())
                    .foregroundStyle(.secondary).font(.callout.monospacedDigit())
            }
        }
    }
}
struct ArticleList: View {
    @EnvironmentObject private var store: NewsStore
    @AppStorage("accentColorHex") private var accent = AppAccent.defaultHex
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @AppStorage("articleSwipeLeft") private var swipeLeft = ArticleSwipeAction.star
    @AppStorage("articleSwipeRight") private var swipeRight = ArticleSwipeAction.read
    @AppStorage("articleSwipeFull") private var fullSwipe = true
    private var leadingSwipe: ArticleSwipeAction { layoutDirection == .leftToRight ? swipeRight : swipeLeft }
    private var trailingSwipe: ArticleSwipeAction { layoutDirection == .leftToRight ? swipeLeft : swipeRight }
    let selection: NewsSelection
    var showLibrary: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("appTheme") private var designRaw = AppTheme.classic.rawValue
    var design: AppDesign { (AppTheme(rawValue: designRaw) ?? .classic).design }
    @State private var search = ""
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    @State private var path: [Int] = []
    @State private var settings = false
    @State private var addingLocalFeed = false
    @State private var importingLocalFeeds = false
    @State private var readerOrder: [Int] = []
    @State private var selecting = false
    @State private var selected = Set<Int>()
    @State private var saveSearch = false
    @State private var saveLink = false
    @State private var bulkDate = false
    @State private var readBefore = Calendar.current.startOfDay(for: Date())
    @State private var revealHidden = false
    @State private var undoBatch: [Article] = []
    @State private var undoToken = UUID()
    @AppStorage("oldestFirst") private var oldestFirst = false
    @AppStorage("unreadOnly") private var unreadOnly = false
    var title: String {
        switch selection {
        case .all: return "All articles"
        case .unread: return "Unread"
        case .today: return "Today"
        case .starred: return "Starred"
        case .saved: return "Read later"
        case .recent: return "Recently read"
        case .resume: return "Continue reading"
        case .mustRead: return "Must Read"
        case .shortReads: return "Short reads"
        case .hidden: return "Hidden articles"
        case .search(let id): return store.local.searches.first { $0.id == id }?.name ?? "Saved search"
        case .feed(let id): return store.snapshot.feeds.first { $0.id == id }?.title ?? "Feed"
        case .folder(let id): return store.snapshot.folders.first { $0.id == id }?.name ?? "Folder"
        }
    }
    var allowsUnreadFilter: Bool {
        switch selection { case .feed, .folder, .today: return true; default: return false }
    }
    var emptyTitle: String {
        if !search.isEmpty { return "No matching articles" }
        if store.syncing { return "Refreshing articles…" }
        if store.error != nil { return "Could not refresh" }
        switch selection {
        case .unread: return "All caught up"
        case .starred: return "No starred articles"
        case .today: return "No articles today"
        default: return allowsUnreadFilter && unreadOnly ? "No unread articles" : "No articles yet"
        }
    }
    var articles: [Article] {
        var items = store.allArticles.filter { item in
            let matches: Bool
            switch selection {
            case .all: matches = true
            case .unread: matches = item.unread
            case .today: matches = Calendar.current.isDateInToday(item.date)
            case .starred: matches = item.starred
            case .saved: matches = store.record(item.id).saved
            case .recent: matches = store.record(item.id).lastOpened != nil
            case .resume: let progress = store.record(item.id).progress; matches = progress > 0 && progress < 0.95
            case .mustRead: matches = store.options(item.feedId).mustRead && item.unread
            case .shortReads: matches = item.readingMinutes <= 5 && item.unread
            case .hidden: matches = store.local.rules.contains { $0.matches(item) }
            case .search(let id): matches = store.local.searches.first { $0.id == id }?.matches(item, record: store.record(item.id)) ?? false
            case .feed(let id): matches = item.feedId == id
            case .folder(let id): matches = store.snapshot.feeds.contains { $0.id == item.feedId && $0.folderId == id }
            }
            let visible = revealHidden || selection == .hidden || selection == .saved || selection == .recent || !store.local.rules.contains { $0.matches(item) }
            return matches && visible && (!allowsUnreadFilter || !unreadOnly || item.unread) && item.matches(search)
        }.sorted { left, right in
            if selection == .recent || selection == .resume { return (store.record(left.id).lastOpened ?? .distantPast) > (store.record(right.id).lastOpened ?? .distantPast) }
            return left.date == right.date ? left.id > right.id : (oldestFirst ? left.date < right.date : left.date > right.date)
        }
        if store.local.groupDuplicates && !revealHidden && selection != .saved && selection != .recent {
            var seen = Set<String>(); items = items.filter { seen.insert($0.duplicateKey).inserted }
        }
        return items
    }
    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if searching { searchBar }
                DesignHeader(title: title, subtitle: "\(articles.count) stories · LotsOfReading")
                if let error = store.error {
                    HStack { Image(systemName: "exclamationmark.triangle"); Text(error).font(.caption); Spacer(); Button("Retry") { Task { await store.sync() } } }.padding().background(.orange.opacity(0.12))
                }
                if !undoBatch.isEmpty {
                    HStack(spacing: 12) {
                        Text("Marked \(undoBatch.count) articles read")
                        Spacer(minLength: 0)
                        Button("Undo") { store.markUnread(undoBatch); dismissUndo() }
                        Button(action: dismissUndo) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                            .accessibilityLabel("Dismiss read notification")
                    }.font(.callout).padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 4).background(.tint.opacity(0.1))
                }
                if allowsUnreadFilter && unreadOnly {
                    HStack { Label("Unread only", systemImage: "line.3.horizontal.decrease"); Spacer(); Button("Show all") { unreadOnly = false } }.font(.caption).padding(.horizontal).padding(.vertical, 8)
                }
                List {
                    ForEach(articles) { article in
                        articleLink(article)
                            .themedRows()
                            .listRowSeparator(.visible)
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                            .contextMenu {
                                Button(article.unread ? "Mark read" : "Mark unread", systemImage: "envelope") { store.change(article, kind: .read, value: article.unread) }
                                Button(article.starred ? "Remove star" : "Star article", systemImage: "star") { store.change(article, kind: .star, value: !article.starred) }
                                Button(store.record(article.id).saved ? "Remove from read later" : "Save for later", systemImage: "bookmark") { store.toggleSaved(article) }
                                Button("Mark above read") { if let index = articles.firstIndex(where: { $0.id == article.id }) { markRead(Array(articles.prefix(index))) } }
                                Button("Mark below read") { if let index = articles.firstIndex(where: { $0.id == article.id }) { markRead(Array(articles.dropFirst(index + 1))) } }
                                if let url = article.url.flatMap(URL.init(string:)), ["http", "https"].contains(url.scheme ?? "") { ShareLink(item: url); Link("Open original", destination: url) }
                            }
                            .articleSwipeActions(edge: .leading, action: leadingSwipe, allowsFullSwipe: fullSwipe) {
                                swipeActionButton(leadingSwipe, article: article)
                            }
                            .articleSwipeActions(edge: .trailing, action: trailingSwipe, allowsFullSwipe: fullSwipe) {
                                swipeActionButton(trailingSwipe, article: article)
                            }
                    }
                }.listStyle(.plain).themedScreen()
                .accessibilityIdentifier("Article list")
                // Let the final row scroll clear of the floating controls and home indicator.
                .contentMargins(.bottom, selecting && dynamicTypeSize.isAccessibilitySize ? 184 : 112, for: .scrollContent)
                .ignoresSafeArea(.container, edges: .bottom)
                .overlay {
                    if articles.isEmpty {
                        if store.account?.isLocal == true && store.snapshot.feeds.isEmpty && search.isEmpty {
                            ContentUnavailableView {
                                Label("Your reading starts here", systemImage: "newspaper")
                            } description: {
                                Text("Add an RSS or Atom feed, or bring your subscriptions from another reader.")
                            } actions: {
                                Button("Add a feed", systemImage: "plus") { addingLocalFeed = true }
                                    .buttonStyle(.borderedProminent)
                                    .foregroundStyle((AppTheme(rawValue: designRaw) ?? .classic).colorScheme == .dark ? Color.black : Color.white)
                                Button("Import OPML", systemImage: "square.and.arrow.down") { importingLocalFeeds = true }
                            }
                        } else { ContentUnavailableView(emptyTitle, systemImage: search.isEmpty ? "tray" : "magnifyingglass", description: Text(search.isEmpty ? "Pull to refresh or choose another feed." : "Try a different search.")) }
                    }
                }
                .refreshable { await store.sync() }
                .scrollDismissesKeyboard(.interactively)
            }
            .overlay(alignment: .bottomTrailing) { floatingControls }
            .themedScreen()
            .toolbar(.hidden, for: .bottomBar)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden()
            .toolbar(removing: .sidebarToggle)
            .readingBackGesture(perform: showLibrary)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: showLibrary) {
                        Image(systemName: sizeClass == .compact ? "chevron.backward" : "sidebar.left")
                            .foregroundStyle(.tint)
                    }.accessibilityLabel("Show feeds")
                }
            }
            .navigationDestination(for: Int.self) { id in
                ArticleReader(articleID: id, articleIDs: readerOrder).accentedBackNavigation()
            }
            .sheet(isPresented: $settings) { SettingsView() }
            .sheet(isPresented: $addingLocalFeed) { AddSubscriptionView() }
            .sheet(isPresented: $importingLocalFeeds) { NavigationStack { SubscriptionSettingsView().toolbar { Button("Done") { importingLocalFeeds = false } } } }
            .sheet(isPresented: $saveSearch) { SavedSearchEditor(search: SavedSearch(name: search.isEmpty ? title : search, query: search)) }
            .sheet(isPresented: $saveLink) { SaveLinkView() }
            .sheet(isPresented: $bulkDate) { NavigationStack { Form { DatePicker("Before", selection: $readBefore, displayedComponents: .date); Button("Mark older articles read") { markRead(articles.filter { $0.date < readBefore }); bulkDate = false } }.themedScreen().navigationTitle("Mark older read").toolbar { Button("Cancel") { bulkDate = false } } }.presentationDetents([.medium]) }
            .onChange(of: store.openedArticleID, initial: true) { _, id in if let id { readerOrder = store.allArticles.map(\.id); path = [id]; store.openedArticleID = nil } }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { searching = true; searchFocused = true } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("Search articles")
                }
            }
            .onChange(of: path) { _, value in if !value.isEmpty { searchFocused = false } }
            .task(id: undoToken) {
                guard !undoBatch.isEmpty else { return }
                let token = undoToken
                do { try await Task.sleep(for: .seconds(6)) } catch { return }
                guard token == undoToken else { return }
                dismissUndo()
            }
            .onDisappear(perform: dismissUndo)
        }.id(selection)
    }
    private var floatingControls: some View {
        Group {
            if selecting && dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .trailing, spacing: 12) {
                    selectionControls
                    listControls
                }
            } else {
                HStack(spacing: 12) {
                    if selecting { selectionControls }
                    Spacer(minLength: 0)
                    listControls
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
    private var selectionControls: some View {
        FloatingControlCapsule {
            HStack(spacing: 4) {
                Button {
                    markRead(articles.filter { selected.contains($0.id) })
                    selecting = false; selected = []
                } label: {
                    Text("Read (\(selected.count))").padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.disabled(selected.isEmpty)
                Button { selecting = false; selected = [] } label: {
                    Text("Done").padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
            }
            .font(.callout)
        }
    }
    private var listControls: some View {
        FloatingControlCapsule {
            HStack(spacing: 0) {
                if store.syncing { ProgressView().frame(width: 44, height: 44).accessibilityLabel("Refreshing articles") }
                Button(action: markDisplayedRead) {
                    Image(systemName: "checkmark.circle").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Mark all displayed articles as read")
                .disabled(!articles.contains(where: \.unread))
                Menu {
                    Button("Settings", systemImage: "gearshape") { settings = true }
                    Button("Mark these articles read", systemImage: "checkmark.circle", action: markDisplayedRead).disabled(!articles.contains(where: \.unread))
                    Button(selecting ? "Cancel selection" : "Select articles", systemImage: "checkmark.circle") { selecting.toggle(); selected = [] }
                    Button("Save this search", systemImage: "line.3.horizontal.decrease.circle") { saveSearch = true }
                    Button("Save a webpage", systemImage: "bookmark") { saveLink = true }
                    Menu("Display options", systemImage: "slider.horizontal.3") {
                        LayoutPicker()
                        Toggle("Show muted and duplicate articles", isOn: $revealHidden)
                        if allowsUnreadFilter { Toggle("Unread only", isOn: $unreadOnly) }
                        Toggle("Oldest first", isOn: $oldestFirst)
                    }
                    Button("Mark older articles read", systemImage: "calendar") { bulkDate = true }
                    Button(store.account?.isLocal == true ? "Refresh now" : "Sync now", systemImage: "arrow.triangle.2.circlepath") { Task { await store.sync() } }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("List options")
            }
            .font(.system(size: 22))
        }
    }
    @ViewBuilder private func swipeActionButton(_ action: ArticleSwipeAction, article: Article) -> some View {
        Group {
            switch action {
            case .none: EmptyView()
            case .read:
                Button { store.change(article, kind: .read, value: article.unread) } label: {
                    Label(article.unread ? "Mark read" : "Mark unread", systemImage: article.unread ? "envelope.open" : "envelope.badge")
                }
            case .star:
                Button { store.change(article, kind: .star, value: !article.starred) } label: {
                    Label(article.starred ? "Remove star" : "Star article", systemImage: article.starred ? "star.slash" : "star")
                }
            case .readLater:
                Button { store.toggleSaved(article) } label: {
                    Label(store.record(article.id).saved ? "Remove from read later" : "Save for later", systemImage: store.record(article.id).saved ? "bookmark.slash" : "bookmark")
                }
            }
        }.tint(AppAccent.color(accent))
    }
    @ViewBuilder private func articleLink(_ article: Article) -> some View {
        if selecting {
            Button { if selected.contains(article.id) { selected.remove(article.id) } else { selected.insert(article.id) } } label: {
                HStack { Image(systemName: selected.contains(article.id) ? "checkmark.circle.fill" : "circle"); ArticleRow(article: article, feed: store.snapshot.feeds.first { $0.id == article.feedId }) }
            }.buttonStyle(ArticleRowButtonStyle())
        } else {
            Button { readerOrder = articles.map(\.id); path.append(article.id) } label: { ArticleRow(article: article, feed: store.snapshot.feeds.first { $0.id == article.feedId }).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(ArticleRowButtonStyle())
        }
    }
    private func markDisplayedRead() { markRead(articles) }
    private func markRead(_ candidates: [Article]) {
        let batch = candidates.filter(\.unread)
        guard !batch.isEmpty else { return }
        undoBatch = batch
        undoToken = UUID()
        store.markRead(batch)
    }
    private func dismissUndo() {
        undoBatch = []
        undoToken = UUID()
    }
    private var searchBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search downloaded articles", text: $search)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.search).focused($searchFocused)
                    .onSubmit { searchFocused = false }
                if !search.isEmpty {
                    Button { search = ""; searchFocused = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(12)
            .background((AppTheme(rawValue: designRaw) ?? .classic).palette.surface, in: RoundedRectangle(cornerRadius: 12))
            Button("Cancel") { searchFocused = false; searching = false; search = "" }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .task { searchFocused = true }
    }
}
/// A horizontal drag with no swipe action must not activate the row on release.
private struct ArticleRowButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 0) { configuration.label }
            .contentShape(Rectangle())
            .onTapGesture { configuration.trigger() }
    }
}

struct ArticleRow: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let article: Article
    let feed: Feed?
    @AppStorage("articleLayout") private var layoutValue = ArticleLayout.detailedThumbnail.rawValue
    @AppStorage("previewLines") private var previewLines = 2
    @AppStorage("showArticleDate") private var showDate = true
    @AppStorage("appTheme") private var theme = AppTheme.classic.rawValue
    @Environment(\.colorScheme) private var scheme
    var palette: ThemePalette { (AppTheme(rawValue: theme) ?? .classic).palette }
    @AppStorage("appTheme") private var designRaw = AppTheme.classic.rawValue
    var design: AppDesign { (AppTheme(rawValue: designRaw) ?? .classic).design }
    var layout: ArticleLayout { ArticleLayout(rawValue: layoutValue) ?? .detailedThumbnail }
    var body: some View {
        VStack(alignment: .leading, spacing: design == .utility ? 4 : 8) {
            if layout == .cards, let url = article.thumbnailURL(allowHTTP: store.account?.isLocal == true) {
                GeometryReader { geometry in
                    thumbnail(url).frame(width: geometry.size.width, height: 180).clipped()
                }.frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: design == .utility ? 2 : layout.compact ? 4 : 7) {
                    metadata

                    Text(article.headline).font(.system(layout.compact || design == .utility ? .subheadline : design == .editorial ? .title3 : .headline, design: design.fontDesign))
                        .fontWeight(article.unread ? .semibold : .regular)
                        .foregroundStyle(article.unread ? palette.text : palette.secondary).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : layout.compact ? 2 : 3)
                    if !layout.compact && previewLines > 0 {
                        Text(article.summary).font(.subheadline).foregroundStyle(palette.secondary).lineLimit(previewLines)
                    }
                }
                if layout.images && layout != .cards, let url = article.thumbnailURL(allowHTTP: store.account?.isLocal == true) {
                    thumbnail(url).frame(width: layout.compact ? 54 : 80, height: layout.compact ? 54 : 80).clipped().clipShape(RoundedRectangle(cornerRadius: design == .utility || design == .editorial ? 0 : 8))
                }
            }
        }
        .padding(.vertical, layout.compact ? 5 : design == .utility ? 7 : design == .magazine ? 14 : 11)
    }
    private var publicationAge: String {
        guard abs(article.date.timeIntervalSinceNow) >= 60 else { return "Just now" }
        // Format a plain string so SwiftUI does not turn article dates into live counters.
        return article.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }
    @ViewBuilder var metadata: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    if article.unread { Circle().fill(.tint).frame(width: 6, height: 6).accessibilityLabel("Unread") }
                    FeedIcon(feed: feed, size: 22).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                    Text(feed?.title ?? (article.feedId < 0 ? "Saved webpage" : "Feed")).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if showDate && article.pubDate != nil { Text(publicationAge) }
                    if article.starred { Image(systemName: "star.fill").foregroundStyle(.orange).accessibilityLabel("Starred") }
                }
            }.font(.caption).foregroundStyle(palette.secondary)
        } else {
            HStack(spacing: 5) {
                if article.unread { Circle().fill(.tint).frame(width: 6, height: 6).accessibilityLabel("Unread") }
                FeedIcon(feed: feed, size: 18)
                Text(feed?.title ?? (article.feedId < 0 ? "Saved webpage" : "Feed")).lineLimit(1)
                Spacer(minLength: 4)
                if article.starred { Image(systemName: "star.fill").foregroundStyle(.orange).accessibilityLabel("Starred") }
                if showDate && article.pubDate != nil { Text(publicationAge).lineLimit(1) }
            }.font(.system(design == .utility ? .caption2 : .caption, design: design == .utility ? .monospaced : .default)).foregroundStyle(palette.secondary)
        }
    }
    func thumbnail(_ url: URL) -> some View {
        CachedThumbnail(url: url)
    }
}
