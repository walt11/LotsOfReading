import SwiftUI

struct SmartViewsSettingsView: View {
    @EnvironmentObject private var store: NewsStore
    @State private var editingSearch: SavedSearch?
    @State private var editingRule: MuteRule?
    var body: some View {
        List {
            Section("Saved searches") {
                ForEach(store.local.searches) { search in
                    Button(search.name) { editingSearch = search }.swipeActions { Button("Delete", role: .destructive) { store.editLocal { $0.searches.removeAll { $0.id == search.id } } } }
                }
                Button("New saved search", systemImage: "plus") { editingSearch = SavedSearch() }
            }.themedRows()
            Section("Mute filters") {
                ForEach(store.local.rules) { rule in
                    Button { editingRule = rule } label: { HStack { VStack(alignment: .leading) { Text(rule.phrase); Text(rule.field.rawValue.capitalized + (rule.enabled ? "" : " · Paused")).font(.caption).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) } }
                        .swipeActions { Button("Delete", role: .destructive) { store.editLocal { $0.rules.removeAll { $0.id == rule.id } } } }
                }
                Button("New mute filter", systemImage: "plus") { editingRule = MuteRule() }
            }.themedRows()
            Section {
                Toggle("Group duplicate article URLs", isOn: Binding(get: { store.local.groupDuplicates }, set: { value in store.editLocal { $0.groupDuplicates = value } }))
            } footer: { Text("Muted articles stay unread on your server. Find them in Hidden articles, or choose “Show muted and duplicate articles” in the list menu. Filters, saved searches, and tags are local to this account on this device.") }.themedRows()
        }.themedScreen().navigationTitle("Searches & filters").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingSearch) { SavedSearchEditor(search: $0) }
        .sheet(item: $editingRule) { MuteRuleEditor(rule: $0) }
    }
}
struct SavedSearchEditor: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    @State var search: SavedSearch
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Name", text: $search.name); TextField("Search words", text: $search.query); Toggle("Unread only", isOn: $search.unreadOnly) }.themedRows()
                Section("Narrow results") {
                    Picker("Feed", selection: $search.feedID) { Text("All feeds").tag(Int?.none); ForEach(store.snapshot.feeds) { Text($0.title).tag(Optional($0.id)) } }
                    Picker("Published", selection: $search.days) { Text("Any time").tag(0); ForEach([1, 2, 7, 30], id: \.self) { Text("Last \($0) days").tag($0) } }
                    Picker("Reading time", selection: $search.maxMinutes) { Text("Any length").tag(0); ForEach([3, 5, 10, 20], id: \.self) { Text("Up to \($0) minutes").tag($0) } }
                    TextField("Tag (optional)", text: $search.tag)
                }.themedRows()
                Section { Text("\(store.allArticles.filter { search.matches($0, record: store.record($0.id)) }.count) matching articles").foregroundStyle(.secondary) }.themedRows()
            }.themedScreen().navigationTitle("Saved search").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    search.name = search.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.editLocal { value in value.searches.removeAll { $0.id == search.id }; value.searches.append(search) }; dismiss()
                }.disabled(search.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
    }
}
struct MuteRuleEditor: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    @State var rule: MuteRule
    var body: some View {
        NavigationStack {
            Form {
                TextField("Word or phrase to mute", text: $rule.phrase)
                Picker("Match in", selection: $rule.field) { ForEach(MuteRule.Field.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                Picker("Feed", selection: $rule.feedID) { Text("All feeds").tag(Int?.none); ForEach(store.snapshot.feeds) { Text($0.title).tag(Optional($0.id)) } }
                Toggle("Enabled", isOn: $rule.enabled)
                Text("\(store.allArticles.filter { rule.matches($0) }.count) matching articles").foregroundStyle(.secondary)
            }.themedRows().themedScreen().navigationTitle("Mute filter").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    rule.phrase = rule.phrase.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.editLocal { value in value.rules.removeAll { $0.id == rule.id }; value.rules.append(rule) }; dismiss()
                }.disabled(rule.phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
    }
}
struct SaveLinkView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                TextField("https://example.com/article", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Text("Saved webpages are kept in Read later on this device, separate from your server subscriptions.").font(.caption).foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.red) }; if busy { ProgressView() }
            }.themedRows().themedScreen().navigationTitle("Save webpage")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { guard let address = WebContent.validURL(url) else { return }; busy = true; Task { do { try await store.saveWebpage(address); dismiss() } catch { self.error = error.localizedDescription }; busy = false } }.disabled(busy || WebContent.validURL(url) == nil) }
            }
        }
    }
}
