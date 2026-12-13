import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appTheme") private var theme = AppTheme.classic.rawValue
    @AppStorage("accentColorHex") private var accent = AppAccent.defaultHex
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { AccountsView().accentedBackNavigation() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.fill").font(.largeTitle).foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.demo ? "Demo account" : store.account?.displayName ?? "Accounts").font(.headline)
                                Text(store.demo ? "Explore LotsOfReading" : store.account?.detail ?? "Manage your accounts").font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 6)
                    }
                }.themedRows()
                Section("Make it yours") {
                    NavigationLink { ThemeChooser().accentedBackNavigation() } label: { SettingLabel("App theme", icon: "paintpalette", detail: (AppTheme(rawValue: theme) ?? .classic).title) }.accessibilityIdentifier("App theme")
                    NavigationLink { AccentColorSettingsView().accentedBackNavigation() } label: { SettingLabel("Accent color", icon: "paintbrush.pointed", detail: AppAccent.name(accent)) }.accessibilityIdentifier("Accent color")
                    NavigationLink { AppearanceSettingsView().accentedBackNavigation() } label: { SettingLabel("Article list", icon: "list.bullet.rectangle") }
                    NavigationLink { ReadingSettingsView().accentedBackNavigation() } label: { SettingLabel("Reading", icon: "book") }
                }.themedRows()
                Section("Your library") {
                    NavigationLink { SubscriptionSettingsView().accentedBackNavigation() } label: { SettingLabel("Subscriptions & OPML", icon: "dot.radiowaves.left.and.right") }
                    NavigationLink { SmartViewsSettingsView().accentedBackNavigation() } label: { SettingLabel("Saved searches & filters", icon: "line.3.horizontal.decrease.circle") }
                    NavigationLink { SyncSettingsView().accentedBackNavigation() } label: { SettingLabel("Sync & offline", icon: "arrow.triangle.2.circlepath") }
                    NavigationLink { NotificationSettingsView().accentedBackNavigation() } label: { SettingLabel("Notifications", icon: "bell") }
                }.themedRows()
                Section {
                    Text("LotsOfReading\nAn independent RSS, Atom, and JSON feed reader, with FreshRSS and Nextcloud News sync.").font(.footnote).foregroundStyle(.secondary)
                    Link(destination: URL(string: "https://walt11.github.io/LotsOfReading/support/")!) {
                        SettingLabel("Support", icon: "questionmark.circle")
                    }
                    Link(destination: URL(string: "https://walt11.github.io/LotsOfReading/privacy/")!) {
                        SettingLabel("Privacy policy", icon: "hand.raised")
                    }
                    Link(destination: URL(string: "mailto:LotsOfReading@jwalter.net")!) {
                        SettingLabel("Contact support", icon: "envelope")
                    }
                    NavigationLink { AcknowledgmentsView().accentedBackNavigation() } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Credits & licenses")
                            Text("Mozilla Readability")
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }
                } header: { Text("About") } footer: {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("LotsOfReading is an independent app. It is not affiliated with, endorsed by, or sponsored by the FreshRSS or Nextcloud projects.")
                        Text("© 2026 John Walter. All rights reserved.")
                    }
                }.themedRows()
            }.themedScreen().navigationTitle("Settings").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } }
        }
    }
}
struct AcknowledgmentsView: View {
    private var copyright: String {
        Bundle.main.url(forResource: "Readability-LICENSE", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0) } ?? "Mozilla Readability · Apache License 2.0"
    }
    private var license: String {
        Bundle.main.url(forResource: "Apache-2.0", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0) } ?? ""
    }
    var body: some View {
        List {
            Section("Mozilla Readability") {
                Text("Article extraction · Apache License 2.0")
                    .font(.subheadline).foregroundStyle(.secondary)
                NavigationLink("Mozilla Readability license") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            Text("Mozilla Readability").font(.title2.bold())
                            Text(copyright)
                            if !license.isEmpty { Divider(); Text(license) }
                        }.font(.footnote).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding()
                    }.themedScreen().accentedBackNavigation().navigationTitle("Mozilla Readability").navigationBarTitleDisplayMode(.inline)
                }
            }.themedRows()
        }.themedScreen().navigationTitle("Credits & licenses").navigationBarTitleDisplayMode(.inline)
    }
}
struct SettingLabel: View {
    let title: String
    let icon: String
    var detail: String? = nil
    init(_ title: String, icon: String, detail: String? = nil) { self.title = title; self.icon = icon; self.detail = detail }
    var body: some View { HStack(spacing: 12) { Image(systemName: icon).foregroundStyle(.tint).frame(width: 24); Text(title); Spacer(); if let detail { Text(detail).foregroundStyle(.secondary).font(.subheadline) } }.padding(.vertical, 4) }
}
struct AppearanceSettingsView: View {
    @AppStorage("oldestFirst") private var oldestFirst = false
    @AppStorage("previewLines") private var previewLines = 2
    @AppStorage("showArticleDate") private var showDate = true
    var body: some View {
        Form {
            Section { LayoutPicker(); Picker("Preview lines", selection: $previewLines) { ForEach(0...4, id: \.self) { Text($0 == 0 ? "None" : "\($0)").tag($0) } } } footer: { Text("Preview lines apply to detailed and card layouts.") }.themedRows()
            Section { Toggle("Show article date", isOn: $showDate); Toggle("Oldest articles first", isOn: $oldestFirst) }.themedRows()
            Section {
                NavigationLink { SwipeActionsSettingsView().accentedBackNavigation() } label: {
                    SettingLabel("Swipe actions", icon: "hand.draw")
                }
            }.themedRows()
        }.themedScreen().navigationTitle("Article list").navigationBarTitleDisplayMode(.inline)
    }
}
struct ReadingSettingsView: View {
    @AppStorage("markReadOnOpen") private var markRead = true
    @AppStorage("readerSerif") private var serif = false
    @AppStorage("readerSize") private var size = 19.0
    var body: some View {
        Form {
            Section { Toggle("Mark read when opened", isOn: $markRead) }.themedRows()
            Section("Article text") {
                Toggle("Use serif body text", isOn: $serif)
                LabeledContent("Text size", value: "\(Int(size)) pt")
                Slider(value: $size, in: 14...30, step: 1).accessibilityLabel("Text size")
                Text("A comfortable place to read.").font(.system(size: size, design: serif ? .serif : .default)).padding(.vertical, 8)
            }.themedRows()
            Section { Text("Choose Feed text, Full article, or Original website in each article’s menu. Use “Remember source for this feed” to make it the default for that subscription.").font(.footnote).foregroundStyle(.secondary) }.themedRows()
        }.themedScreen().navigationTitle("Reading").navigationBarTitleDisplayMode(.inline)
    }
}
struct SyncSettingsView: View {
    @EnvironmentObject private var store: NewsStore
    @AppStorage("refreshOnOpening") private var opening = true
    @AppStorage("refreshOnReturn") private var returning = true
    @AppStorage("backgroundRefresh") private var background = false
    @AppStorage("offlineDownload") private var download = false
    @AppStorage("downloadFullText") private var fullText = false
    @AppStorage("wifiOnlyDownloads") private var wifi = true
    @AppStorage("cacheLimitMB") private var limit = 500
    @AppStorage("cacheRetentionDays") private var days = 30
    @State private var bytes: Int64 = 0
    var body: some View {
        Form {
            Section {
                Toggle("Refresh on opening", isOn: $opening)
                Toggle("Refresh when returning", isOn: $returning)
                Toggle("Background refresh", isOn: $background).onChange(of: background) { _, _ in AppDelegate.schedule() }
            } header: { Text("Refresh") } footer: { Text(store.account?.isLocal == true ? "Feeds are fetched directly from their publishers. iOS chooses when background refresh runs." : "iOS chooses when background refresh runs. Feed publishing updates are controlled by your server.") }.themedRows()
            Section {
                Toggle("Download unread & saved articles", isOn: $download)
                Toggle("Download full article text", isOn: $fullText)
                Toggle("Wi-Fi only downloads", isOn: $wifi)
                if let status = store.downloadStatus { HStack { ProgressView(); Text(status).font(.caption) }; Button("Stop downloads") { store.stopDownloads() } }
                else { Button("Download now") { store.startOfflineDownloads(force: true) }.disabled(store.demo) }
            } header: { Text("Offline reading") } footer: { Text("Downloads include images. Feed text and read/star changes are always saved on this device. Wi-Fi only applies to downloads; opening an article can use mobile data.") }.themedRows()
            Section("Storage") {
                LabeledContent("Downloaded media & full text", value: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                Picker("Cache limit", selection: $limit) { ForEach([100, 250, 500, 1000, 2000], id: \.self) { Text($0 >= 1000 ? "\($0 / 1000) GB" : "\($0) MB").tag($0) } }
                Picker("Keep downloads", selection: $days) { ForEach([7, 30, 90, 365], id: \.self) { Text("\($0) days").tag($0) } }
                Button("Clear downloaded media", role: .destructive) { store.stopDownloads(); Task { await OfflineCache.shared.clear(); bytes = await OfflineCache.shared.usage() } }
            }.themedRows()
            Section("Status") {
                LabeledContent("Articles", value: store.snapshot.articles.count.formatted())
                if store.account?.isLocal != true { LabeledContent("Pending changes", value: store.snapshot.pending.count.formatted()) }
                if let last = store.snapshot.lastSync { LabeledContent("Last refreshed", value: last.formatted(date: .abbreviated, time: .shortened)) }
                Button(store.account?.isLocal == true ? "Refresh now" : "Sync now") { Task { await store.sync() } }.disabled(store.demo || store.syncing)
                if let error = store.error { Text(error).font(.caption).foregroundStyle(.red) }
            }.themedRows()
        }.themedScreen().navigationTitle("Sync & offline").navigationBarTitleDisplayMode(.inline)
        .task { bytes = await OfflineCache.shared.usage() }
        .onChange(of: limit) { _, _ in Task { await OfflineCache.shared.cleanup(); bytes = await OfflineCache.shared.usage() } }
        .onChange(of: days) { _, _ in Task { await OfflineCache.shared.cleanup(); bytes = await OfflineCache.shared.usage() } }
        .onChange(of: store.downloadStatus) { _, status in if status == nil { Task { bytes = await OfflineCache.shared.usage() } } }
    }
}
struct SubscriptionSettingsView: View {
    @EnvironmentObject private var store: NewsStore
    @State private var exporting = false
    @State private var importing = false
    @State private var preview: [OPMLFeed] = []
    @State private var showPreview = false
    @State private var error: String?
    var body: some View {
        Form {
            Section {
                NavigationLink("Manage feeds") { ManageSubscriptionsView().accentedBackNavigation() }
                NavigationLink("Manage folders") { ManageFoldersView().accentedBackNavigation() }
            }.themedRows()
            Section {
                Button("Import subscriptions (OPML)", systemImage: "square.and.arrow.down") { importing = true }.disabled(store.demo)
                Button("Export subscriptions (OPML)", systemImage: "square.and.arrow.up") { exporting = true }
            } header: { Text("Import & export") } footer: { Text("OPML includes feed addresses and folders. It does not include articles, passwords, read status, or tags.") }.themedRows()
            if let error { Section { Text(error).foregroundStyle(.red) }.themedRows() }
        }.themedScreen().navigationTitle("Subscriptions & OPML").navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: SubscriptionDocument(snapshot: store.snapshot), contentType: .xml, defaultFilename: "LotsOfReading.opml") { result in if case .failure(let error) = result { self.error = error.localizedDescription } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.xml, .data]) { result in
            do {
                let url = try result.get(), allowed = url.startAccessingSecurityScopedResource(); defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                preview = try OPMLParser.parse(Data(contentsOf: url)); showPreview = true
            } catch { self.error = error.localizedDescription }
        }
        .sheet(isPresented: $showPreview) { OPMLPreviewView(feeds: preview) }
    }
}
struct OPMLPreviewView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    let feeds: [OPMLFeed]
    @State private var selected = Set<String>()
    @State private var busy = false
    @State private var progress = ""
    @State private var failures: [String] = []
    @State private var completed = false
    var newFeeds: [OPMLFeed] { feeds.filter { candidate in !store.snapshot.feeds.contains { feed in
        store.account?.isLocal == true ? LocalFeedClient.normalizedURL(feed.url ?? "") == LocalFeedClient.normalizedURL(candidate.url) : feed.url == candidate.url
    } } }
    var body: some View {
        NavigationStack {
            List {
                Section { Text("\(newFeeds.count) new feeds · \(feeds.count - newFeeds.count) already subscribed"); Text("Nested folders are imported using their innermost folder name.").font(.caption).foregroundStyle(.secondary) }.themedRows()
                if !progress.isEmpty { Section { Text(progress); if busy { ProgressView() } }.themedRows() }
                if !failures.isEmpty { Section("Could not import") { ForEach(failures, id: \.self) { Text($0).font(.caption).foregroundStyle(.red) } }.themedRows() }
                if !completed {
                    Section { ForEach(newFeeds) { feed in
                        Button { if selected.contains(feed.id) { selected.remove(feed.id) } else { selected.insert(feed.id) } } label: {
                            HStack { Image(systemName: selected.contains(feed.id) ? "checkmark.circle.fill" : "circle"); VStack(alignment: .leading) { Text(feed.title); Text(feed.folder ?? "No folder").font(.caption).foregroundStyle(.secondary) } }
                        }.disabled(busy)
                    } }.themedRows()
                }
            }.themedScreen().navigationTitle("Import preview").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(completed ? "Done" : "Cancel") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { if !completed { Button("Import (\(selected.count))") {
                    busy = true
                    Task { failures = await store.importFeeds(newFeeds.filter { selected.contains($0.id) }) { index, count in progress = "Importing \(index) of \(count)…" }; busy = false; completed = true; progress = failures.isEmpty ? "Import complete" : "Import finished with \(failures.count) errors" }
                }.disabled(busy || selected.isEmpty) } }
            }.interactiveDismissDisabled(busy)
            .onAppear { selected = Set(newFeeds.map(\.id)) }
        }
    }
}
struct AccountsView: View {
    @EnvironmentObject private var store: NewsStore
    @State private var adding = false
    @State private var removing = false
    var body: some View {
        Form {
            Section {
                ForEach(store.accounts, id: \.id) { account in
                    Button { store.switchAccount(account) } label: {
                        HStack { VStack(alignment: .leading, spacing: 4) { Text(account.displayName); Text(account.detail).font(.caption).foregroundStyle(.secondary) }; Spacer(); if !store.demo && store.account?.id == account.id { Image(systemName: "checkmark") } }
                    }
                }
                Button("Add account", systemImage: "plus") { adding = true }
            } footer: { Text("Each account has a separate library. On this device needs no login and does not sync across devices. Server passwords stay in the device Keychain.") }.themedRows()
            Section { Button(store.demo ? "Leave demo" : "Remove current account", role: .destructive) { removing = true } }.themedRows()
        }.themedScreen().navigationTitle("Accounts")
        .sheet(isPresented: $adding) { LoginView(addingAccount: true) }
        .confirmationDialog(store.demo ? "Leave demo?" : store.account?.isLocal == true ? "Delete this local library? Its subscriptions, articles, favorites, and tags will be removed. Export OPML first to keep a copy of your subscriptions." : "Remove this account from this device? Its downloaded articles, tags, and unsynced changes will be removed.", isPresented: $removing, titleVisibility: .visible) { Button(store.demo ? "Leave demo" : "Remove account", role: .destructive) { store.signOut() } }
    }
}
struct NotificationSettingsView: View {
    @EnvironmentObject private var store: NewsStore
    @AppStorage("notificationsEnabled") private var enabled = false
    @State private var permission = ""
    var body: some View {
        Form {
            Section {
                Toggle("Article notifications", isOn: $enabled).onChange(of: enabled) { _, value in if value { Task { do { let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]); if !granted { enabled = false; permission = "Notifications are disabled in iOS Settings." } } catch { enabled = false; permission = error.localizedDescription } } } }
                if !permission.isEmpty { Text(permission).font(.caption).foregroundStyle(.secondary); Link("Open iOS Settings", destination: URL(string: UIApplication.openSettingsURLString)!) }
            } footer: { Text("Alerts arrive when a refresh finds new matching articles. Enable background refresh for alerts while the app is closed; delivery timing is controlled by iOS.") }.themedRows()
            Section("Matching topics") { TextField("Keywords, separated by commas", text: Binding(get: { store.local.notificationKeywords }, set: { text in store.editLocal { $0.notificationKeywords = text } })) }.themedRows()
            Section("Selected feeds") {
                ForEach(store.snapshot.feeds) { feed in Toggle(feed.title, isOn: Binding(get: { store.options(feed.id).notify }, set: { value in var options = store.options(feed.id); options.notify = value; store.setOptions(options, feedID: feed.id) })) }
            }.themedRows()
        }.themedScreen().navigationTitle("Notifications").navigationBarTitleDisplayMode(.inline)
    }
}
struct AddSubscriptionView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    @State private var value: String
    private let onFinish: (() -> Void)?
    private let onAddressChange: ((String) -> Void)?
    init(initialURL: String = "", onFinish: (() -> Void)? = nil, onAddressChange: ((String) -> Void)? = nil) {
        _value = State(initialValue: initialURL); self.onFinish = onFinish; self.onAddressChange = onAddressChange
    }
    private func finish() { if let onFinish { onFinish() } else { dismiss() } }
    @State private var folder = 0
    @State private var busy = false
    @State private var error: String?
    @State private var candidates: [DiscoveredFeed] = []
    @State private var selectedURL = ""
    var body: some View {
        NavigationStack {
            Form {
                if onFinish != nil {
                    Section("Add to account") {
                        if store.accounts.count > 1 {
                            Picker("Account", selection: Binding(get: { store.account?.id ?? "" }, set: { id in
                                if let account = store.accounts.first(where: { $0.id == id }), account.id != store.account?.id { store.switchAccount(account) }
                            })) {
                                ForEach(store.accounts, id: \.id) { account in
                                    Text(account.subscriptionLabel).tag(account.id)
                                }
                            }
                        } else if let account = store.account { Text(account.subscriptionLabel) }
                    }.themedRows()
                }
                Section { TextField("Feed or website URL", text: $value).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Button("Find feeds") { busy = true; error = nil; Task { do { candidates = try await FeedDiscovery.discover(value); selectedURL = candidates.first?.url.absoluteString ?? "" } catch { self.error = error.localizedDescription }; busy = false } }.disabled(value.isEmpty)
                }.themedRows()
                if !candidates.isEmpty { Section("Available feeds") { Picker("Feed", selection: $selectedURL) { ForEach(candidates) { Text($0.title).tag($0.url.absoluteString) } } }.themedRows() }
                Section { Picker("Folder", selection: $folder) { Text("No folder").tag(0); ForEach(store.snapshot.folders) { Text($0.name).tag($0.id) } } }.themedRows()
                if let error { Section { Text(error).foregroundStyle(.red) }.themedRows() }
            }.disabled(busy).themedScreen().navigationTitle("Add feed").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { finish() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { Button { busy = true; Task { do { try await store.addFeed(url: selectedURL.isEmpty ? value : selectedURL, folder: folder); finish() } catch { self.error = error.localizedDescription }; busy = false } } label: { if busy { ProgressView() } else { Text("Add") } }.disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy || store.demo) }
            }.onChange(of: value) { _, _ in candidates = []; selectedURL = ""; onAddressChange?(value) }
        }
    }
}
struct ManageSubscriptionsView: View {
    @EnvironmentObject private var store: NewsStore
    @State private var search = ""
    @State private var adding = false
    var body: some View {
        List {
            ForEach(store.snapshot.feeds.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { feed in
                NavigationLink { EditSubscriptionView(feed: feed).accentedBackNavigation() } label: {
                    HStack(spacing: 12) { FeedIcon(feed: feed, size: 28); VStack(alignment: .leading) { Text(feed.title); Text(store.snapshot.folders.first { $0.id == feed.folderId }?.name ?? "No folder").font(.caption).foregroundStyle(.secondary) } }
                }.themedRows()
            }
        }.themedScreen().navigationTitle("Subscriptions").searchable(text: $search)
        .toolbar { Button("Add", systemImage: "plus") { adding = true }.disabled(store.demo) }
        .sheet(isPresented: $adding) { AddSubscriptionView() }
    }
}
struct EditSubscriptionView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    let feed: Feed
    @State private var title = ""
    @State private var folder = 0
    @State private var newFolder = ""
    @State private var options = FeedOptions()
    @State private var busy = false
    @State private var deleting = false
    @State private var error: String?
    var body: some View {
        Form {
            Section("Subscription") {
                TextField("Title", text: $title)
                Picker("Folder", selection: $folder) { Text("No folder").tag(0); ForEach(store.snapshot.folders) { Text($0.name).tag($0.id) } }
                if store.account?.service == "freshrss" { TextField("Or move to a new folder", text: $newFolder) }
                if let url = feed.url { Text(url).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                if let failure = store.snapshot.localFeedStates?[feed.id]?.error { Label(failure, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            }.themedRows()
            Section("Reading") {
                Picker("Open articles as", selection: $options.mode) { ForEach(ReaderMode.allCases) { Text($0.title).tag($0) } }
                Toggle("Include in Must Read", isOn: $options.mustRead)
                Toggle("Notify about new articles", isOn: $options.notify)
            }.themedRows()
            Section {
                Button("Save changes") {
                    busy = true
                    let owner = store.contextID
                    Task {
                        do {
                            if title != feed.title { try await store.updateFeed(feed, title: title.trimmingCharacters(in: .whitespacesAndNewlines)) }
                            if folder != (feed.folderId ?? 0) || !newFolder.isEmpty { try await store.moveFeed(feed, folderID: folder, newFolderName: newFolder.trimmingCharacters(in: .whitespacesAndNewlines)) }
                            guard owner == store.contextID else { return }
                            store.setOptions(options, feedID: feed.id); dismiss()
                        } catch { self.error = error.localizedDescription }; busy = false
                    }
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Unsubscribe", role: .destructive) { deleting = true }.disabled(store.demo)
                if busy { ProgressView() }; if let error { Text(error).foregroundStyle(.red) }
            }.themedRows()
        }.disabled(busy).themedScreen().navigationTitle("Feed settings").navigationBarTitleDisplayMode(.inline)
        .onAppear { title = feed.title; folder = feed.folderId ?? 0; options = store.options(feed.id) }
        .confirmationDialog("Unsubscribe from \(feed.title)?", isPresented: $deleting, titleVisibility: .visible) { Button("Unsubscribe", role: .destructive) { busy = true; Task { do { try await store.deleteFeed(feed); dismiss() } catch { self.error = error.localizedDescription }; busy = false } } }
    }
}
struct ManageFoldersView: View {
    @EnvironmentObject private var store: NewsStore
    @State private var name = ""
    @State private var firstFeed = 0
    @State private var error: String?
    @State private var busy = false
    var body: some View {
        Form {
            Section("Folders") { ForEach(store.snapshot.folders) { folder in NavigationLink(folder.name) { FolderEditor(folder: folder).accentedBackNavigation() } } }.themedRows()
            Section("New folder") {
                TextField("Folder name", text: $name)
                if store.account?.service == "freshrss" { Picker("Move a feed into this folder", selection: $firstFeed) { Text("Choose feed").tag(0); ForEach(store.snapshot.feeds) { Text($0.title).tag($0.id) } } }
                Button("Create folder") { busy = true; Task { do { if store.account?.service == "freshrss", let feed = store.snapshot.feeds.first(where: { $0.id == firstFeed }) { try await store.moveFeed(feed, folderID: 0, newFolderName: name) } else { try await store.addFolder(name: name) }; name = "" } catch { self.error = error.localizedDescription }; busy = false } }.disabled(store.demo || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (store.account?.service == "freshrss" && firstFeed == 0))
                if let error { Text(error).foregroundStyle(.red) }; if busy { ProgressView() }
            }.themedRows()
        }.disabled(busy).themedScreen().navigationTitle("Folders")
    }
}
struct FolderEditor: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    let folder: Folder
    @State private var name = ""
    @State private var removing = false
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        Form {
            TextField("Folder name", text: $name)
            Button("Rename folder") { busy = true; Task { do { try await store.renameFolder(folder, name: name.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() } catch { self.error = error.localizedDescription }; busy = false } }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.demo)
            Button("Delete folder", role: .destructive) { removing = true }.disabled(store.demo)
            Text("Deleting a folder moves its feeds to the root. It does not unsubscribe from them.").font(.caption).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red) }; if busy { ProgressView() }
        }.disabled(busy).themedRows().themedScreen().navigationTitle("Edit folder").onAppear { name = folder.name }
        .confirmationDialog("Delete this folder and move its feeds to the root?", isPresented: $removing, titleVisibility: .visible) { Button("Delete folder", role: .destructive) { busy = true; Task { do { try await store.deleteFolder(folder); dismiss() } catch { self.error = error.localizedDescription }; busy = false } } }
    }
}
struct SubscriptionDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.xml] }
    var text: String
    init(snapshot: Snapshot) { text = snapshot.opml }
    init(configuration: ReadConfiguration) throws { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}
