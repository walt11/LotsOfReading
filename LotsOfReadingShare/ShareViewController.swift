import UIKit
import SwiftUI
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        Task { @MainActor in
            var found: URL?
            let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
            for provider in items.flatMap({ $0.attachments ?? [] }) where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                if let item = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier), let url = item as? URL { found = url; break }
            }
            let host = UIHostingController(rootView: ShareReaderView(url: found, finish: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }))
            addChild(host); host.view.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(host.view)
            NSLayoutConstraint.activate([host.view.topAnchor.constraint(equalTo: view.topAnchor), host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor), host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
            host.didMove(toParent: self)
        }
    }
}
struct ShareReaderView: View {
    let url: URL?
    let finish: () -> Void
    @State private var account = ""
    @State private var action = "save"
    @State private var feeds: [DiscoveredFeed] = []
    @State private var selectedFeed = ""
    @State private var busy = false
    @State private var error: String?
    @State private var done = false
    private let library = SharedReaderData.read()
    var body: some View {
        NavigationStack {
            Form {
                if done { Section { Label("Added to LotsOfReading", systemImage: "checkmark.circle.fill"); Text("Open LotsOfReading to finish importing. Your link is safely queued on this device.").font(.subheadline) } }
                else if let url {
                    Section { Text(url.host ?? url.absoluteString).font(.headline); Text(url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                    if library.accounts.isEmpty { Text("Connect an account in LotsOfReading first.") }
                    else {
                        Picker("Account", selection: $account) { ForEach(library.accounts.keys.sorted(), id: \.self) { Text(library.accounts[$0] ?? "Account").tag($0) } }
                        Picker("Action", selection: $action) { Text("Read later").tag("save"); Text("Subscribe").tag("subscribe") }.pickerStyle(.segmented)
                        if action == "subscribe" {
                            if busy { ProgressView("Finding feeds…") }
                            if !feeds.isEmpty { Picker("Feed", selection: $selectedFeed) { ForEach(feeds) { Text($0.title).tag($0.url.absoluteString) } } }
                        }
                        if let error { Text(error).foregroundStyle(.red) }
                        Button(action == "save" ? "Save for later" : "Queue subscription") {
                            do {
                                let target = action == "save" ? url : URL(string: selectedFeed)!
                                try SharedReaderData.enqueue(SharedRequest(accountID: account, url: target, title: target.host ?? "Webpage", action: action)); done = true
                            } catch { self.error = error.localizedDescription }
                        }.disabled(account.isEmpty || busy || (action == "subscribe" && selectedFeed.isEmpty))
                    }
                } else { Text("Share a webpage or feed address to use LotsOfReading.") }
            }.navigationTitle("LotsOfReading").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(done ? "Done" : "Cancel", action: finish) }
            .onAppear { account = library.activeAccount }
            .task(id: action) {
                guard action == "subscribe", let url else { return }; busy = true; error = nil
                do { feeds = try await FeedDiscovery.discover(url.absoluteString); selectedFeed = feeds.first?.url.absoluteString ?? "" } catch { self.error = error.localizedDescription }
                busy = false
            }
        }
    }
}
