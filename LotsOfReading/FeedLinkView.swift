import SwiftUI

struct IncomingFeedRequest: Identifiable, Equatable {
    let id = UUID()
    var address: String
}

extension Account {
    var subscriptionLabel: String {
        if isLocal { return "On this device" }
        return "\(service == "freshrss" ? "FreshRSS" : "Nextcloud News") · \(username) · \(server.host ?? "")"
    }
}

/// External feed links open a review screen, retaining the address through account
/// setup or switching. Replacing the root also closes any previously open sheet.
struct IncomingFeedView: View {
    @EnvironmentObject private var store: NewsStore
    let request: IncomingFeedRequest
    var body: some View {
        Group {
            if store.account != nil && !store.demo {
                AddSubscriptionView(initialURL: request.address, onFinish: {
                    if store.incomingFeed?.id == request.id { store.incomingFeed = nil }
                }, onAddressChange: { address in
                    if store.incomingFeed?.id == request.id { store.incomingFeed?.address = address }
                })
            } else if store.demo && !store.accounts.isEmpty {
                NavigationStack {
                    List {
                        Section("Choose an account for this feed") {
                            ForEach(store.accounts, id: \.id) { account in
                                Button(account.subscriptionLabel) { store.switchAccount(account) }
                            }
                        }.themedRows()
                    }.themedScreen().navigationTitle("Add feed").navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("Cancel") { store.incomingFeed = nil } }
                }
            } else { LoginView() }
        }
    }
}
