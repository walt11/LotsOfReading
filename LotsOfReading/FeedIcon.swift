import SwiftUI

/// A feed's own favicon, with a stable footprint while loading or offline.
struct FeedIcon: View {
    @EnvironmentObject private var store: NewsStore
    @AppStorage("appTheme") private var theme = AppTheme.classic.rawValue
    let feed: Feed?
    var size: CGFloat = 24

    private var palette: ThemePalette { (AppTheme(rawValue: theme) ?? .classic).palette }
    private var initial: String {
        String((feed?.title.plainText ?? "").prefix(1)).uppercased()
    }

    var body: some View {
        AsyncImage(url: feed?.iconURL(relativeTo: store.account?.server, allowHTTP: store.account?.isLocal == true)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit().padding(2)
                    .frame(width: size, height: size)
                    .background(Color.white)
            } else {
                ZStack {
                    palette.accent.opacity(0.12)
                    if initial.isEmpty {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: size * 0.55, weight: .semibold))
                    } else {
                        Text(initial).font(.system(size: size * 0.6, weight: .semibold, design: .rounded))
                    }
                }.foregroundStyle(palette.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
        .accessibilityHidden(true)
    }
}
