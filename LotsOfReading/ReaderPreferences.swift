import SwiftUI

enum ArticleLayout: String, CaseIterable, Identifiable {
    case compact, compactThumbnail, detailed, detailedThumbnail, cards
    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: return "Compact"
        case .compactThumbnail: return "Compact with thumbnail"
        case .detailed: return "Detailed"
        case .detailedThumbnail: return "Detailed with thumbnail"
        case .cards: return "Cards"
        }
    }
    var compact: Bool { self == .compact || self == .compactThumbnail }
    var images: Bool { self == .compactThumbnail || self == .detailedThumbnail || self == .cards }
    static func migrate(_ defaults: UserDefaults = .standard) {
        guard defaults.string(forKey: "articleLayout") == nil else { return }
        let compact = defaults.bool(forKey: "compactList")
        let images = defaults.object(forKey: "showThumbnails") as? Bool ?? true
        let layout: Self = compact ? (images ? .compactThumbnail : .compact) : (images ? .detailedThumbnail : .detailed)
        defaults.set(layout.rawValue, forKey: "articleLayout")
    }
}

enum ArticleSwipeAction: String, CaseIterable, Identifiable {
    case none, read, star, readLater
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "None"
        case .read: return "Read / unread"
        case .star: return "Star / unstar"
        case .readLater: return "Read later"
        }
    }
}

extension View {
    @ViewBuilder func articleSwipeActions<Actions: View>(edge: HorizontalEdge, action: ArticleSwipeAction,
                                                        allowsFullSwipe: Bool, @ViewBuilder content: () -> Actions) -> some View {
        // Disabled directions should not install a native swipe interaction.
        if action == .none { self }
        else { swipeActions(edge: edge, allowsFullSwipe: allowsFullSwipe, content: content) }
    }
}

struct SwipeActionsSettingsView: View {
    @AppStorage("articleSwipeLeft") private var left = ArticleSwipeAction.star
    @AppStorage("articleSwipeRight") private var right = ArticleSwipeAction.read
    @AppStorage("articleSwipeFull") private var fullSwipe = true
    var body: some View {
        Form {
            Section {
                Picker("Swipe left", selection: $left) {
                    ForEach(ArticleSwipeAction.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("Swipe left action")
                Picker("Swipe right", selection: $right) {
                    ForEach(ArticleSwipeAction.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("Swipe right action")
            } footer: {
                Text("Choose an action for each swipe direction in the article list. Choose None to turn off that direction.")
            }.themedRows()
            Section {
                Toggle("Perform on full swipe", isOn: $fullSwipe)
                    .disabled(left == .none && right == .none)
            } footer: {
                Text("When on, a full swipe performs the action immediately. When off, swipe to reveal the button, then tap it.")
            }.themedRows()
            Section {
                Button("Reset swipe actions") { left = .star; right = .read; fullSwipe = true }
                    .disabled(left == .star && right == .read && fullSwipe)
            }.themedRows()
        }.themedScreen().navigationTitle("Swipe actions").navigationBarTitleDisplayMode(.inline)
    }
}

struct LayoutPicker: View {
    @AppStorage("articleLayout") private var layout = ArticleLayout.detailedThumbnail.rawValue
    var body: some View {
        Picker("List layout", selection: $layout) {
            ForEach(ArticleLayout.allCases) { Text($0.title).tag($0.rawValue) }
        }
    }
}

struct ThemePalette {
    let backgroundHex: String
    let surfaceHex: String
    let textHex: String
    let secondaryHex: String
    var background: Color { Color(themeHex: backgroundHex) }
    var surface: Color { Color(themeHex: surfaceHex) }
    var text: Color { Color(themeHex: textHex) }
    var secondary: Color { Color(themeHex: secondaryHex) }
}
extension Color {
    init(themeHex: String) {
        let value = UInt32(themeHex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}
struct ThemeScreen: ViewModifier {
    @AppStorage("appTheme") private var themeValue = AppTheme.classic.rawValue
    @AppStorage("accentColorHex") private var accent = AppAccent.defaultHex
    func body(content: Content) -> some View {
        let selected = AppTheme(rawValue: themeValue) ?? .classic
        let palette = selected.palette
        content.fontDesign(.default)
            .environment(\.defaultMinListRowHeight, 44)
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .environment(\.colorScheme, selected.colorScheme)
            .preferredColorScheme(selected.colorScheme)
            .tint(AppAccent.color(accent))
            .toolbarColorScheme(selected.colorScheme, for: .navigationBar)
            .toolbarBackground(palette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(.hidden, for: .bottomBar)
    }
}
struct FloatingControlCapsule<Content: View>: View {
    @AppStorage("appTheme") private var themeValue = AppTheme.classic.rawValue
    @AppStorage("accentColorHex") private var accent = AppAccent.defaultHex
    @ViewBuilder let content: Content
    var body: some View {
        content
            .foregroundStyle(.tint)
            .tint(AppAccent.color(accent))
            .buttonStyle(AccentControlButtonStyle())
            .padding(4)
            .background(.regularMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder((AppTheme(rawValue: themeValue) ?? .classic).palette.text.opacity(0.1), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }
}
private struct AccentControlButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.tint)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
    }
}
struct ThemeRows: ViewModifier {
    @AppStorage("appTheme") private var themeValue = AppTheme.classic.rawValue
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let selected = AppTheme(rawValue: themeValue) ?? .classic
        let surface = selected.palette.surface
        content.listRowBackground(surface)
    }
}
extension View {
    func themedScreen() -> some View { modifier(ThemeScreen()) }
    func themedRows() -> some View { modifier(ThemeRows()) }
}

enum AppDesign {
    case classic, editorial, utility, magazine
    var fontDesign: Font.Design { self == .editorial ? .serif : .default }
    var css: String {
        switch self {
        case .classic: return "body{max-width:680px}h1{font-size:1.65em;letter-spacing:-.025em}"
        case .editorial: return "body{font-family:Georgia,serif;max-width:640px;line-height:1.75}h1{font-family:Georgia,serif;font-size:1.8em;font-weight:700}header{border-bottom:1px solid currentColor;margin-bottom:24px}header p{font-family:system-ui}"
        case .utility: return "body{font-family:system-ui;max-width:720px;line-height:1.6;padding:0 20px}h1{font-size:1.5em}header p{font-family:ui-monospace,monospace}img,video{border-radius:4px}"
        case .magazine: return "body{font-family:Georgia,serif;max-width:640px;line-height:1.8}h1{font-family:Georgia,serif;font-size:1.7em}header p{font-family:system-ui}img,video{border-radius:6px}"
        }
    }
}
struct DesignHeader: View {
    let title: String
    let subtitle: String
    @AppStorage("appTheme") private var raw = AppTheme.classic.rawValue
    var body: some View {
        if raw == AppTheme.editorial.rawValue {
            HStack { Text("LOTSOFREADING").font(.system(.caption, design: .serif, weight: .bold)).tracking(2); Spacer(); Text(Date(), format: .dateTime.month(.abbreviated).day()).font(.caption) }
                .padding(.horizontal, 20).padding(.vertical, 10)
                .overlay(alignment: .bottom) { Divider() }
                .accessibilityLabel("LotsOfReading edition")
        }
    }
}

enum AppTheme: String, CaseIterable, Identifiable {
    // Raw identifiers preserve installed preferences while replacing the old designs.
    case classic = "classic", midnight = "midnight", paper = "magazine", slate = "utility", editorial = "editorial"
    var id: String { rawValue }
    var title: String {
        switch self { case .classic: return "Light"; case .midnight: return "Dark"; case .paper: return "Paper"; case .slate: return "Slate"; case .editorial: return "Editorial" }
    }
    var design: AppDesign {
        switch self { case .classic, .midnight: return .classic; case .paper: return .magazine; case .slate: return .utility; case .editorial: return .editorial }
    }
    var colorScheme: ColorScheme { self == .midnight || self == .slate ? .dark : .light }
    var palette: ThemePalette {
        switch self {
        case .classic: return ThemePalette(backgroundHex: "#F5F5F7", surfaceHex: "#FFFFFF", textHex: "#1C1C1E", secondaryHex: "#63636A")
        case .midnight: return ThemePalette(backgroundHex: "#000000", surfaceHex: "#111113", textHex: "#F2F2F4", secondaryHex: "#AAAAAF")
        case .paper: return ThemePalette(backgroundHex: "#F1ECE2", surfaceHex: "#FAF6ED", textHex: "#302C26", secondaryHex: "#72695D")
        case .slate: return ThemePalette(backgroundHex: "#171D25", surfaceHex: "#202832", textHex: "#E9EDF2", secondaryHex: "#A6B1BE")
        case .editorial: return ThemePalette(backgroundHex: "#FFFFFF", surfaceHex: "#FFFFFF", textHex: "#202020", secondaryHex: "#666666")
        }
    }
    var detail: String {
        switch self {
        case .classic: return "White surfaces. Clear hierarchy. Familiar iOS typography."
        case .midnight: return "True black canvas. Quiet contrast. Comfortable night reading."
        case .paper: return "Warm paper. Soft spacing. Book-like article typography."
        case .slate: return "Graphite surfaces. Compact rows. Precise metadata."
        case .editorial: return "Black ink. Serif headlines. Fine rules and a small masthead."
        }
    }
    static func migrate(_ defaults: UserDefaults = .standard) {
        guard defaults.string(forKey: "appTheme") == nil else { return }
        let previous = defaults.string(forKey: "appDesign") ?? "classic"
        let theme = defaults.string(forKey: "appearance") == "dark" ? Self.midnight : (Self(rawValue: previous) ?? .classic)
        defaults.set(theme.rawValue, forKey: "appTheme")
    }
}

struct ThemeChooser: View {
    @AppStorage("appTheme") private var raw = AppTheme.classic.rawValue
    var body: some View {
        List {
            ForEach(AppTheme.allCases) { theme in
                Button { raw = theme.rawValue } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { Text(theme.title).font(.headline); Spacer(); if raw == theme.rawValue { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) } }
                        Text(theme.detail).font(.subheadline)
                        VStack(alignment: .leading, spacing: theme.design == .utility ? 3 : 10) {
                            if theme.design == .editorial { Rectangle().frame(height: 1) }
                            Text("THE DAILY READ").font(.system(.caption2, design: .monospaced)).tracking(2)
                            Text("A fresh perspective on your world.").font(.system(theme.design == .editorial ? .title3 : .headline, design: theme.design.fontDesign, weight: .semibold))
                            if theme.design == .editorial || theme.design == .utility { Divider() }
                        }.padding(theme.design == .utility ? 8 : 18)
                            .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.design == .editorial ? 0 : 8))
                    }.padding(16).foregroundStyle(theme.palette.text)
                        .environment(\.colorScheme, theme.colorScheme)
                        .background(theme.palette.background, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .accessibilityIdentifier("Theme-" + theme.rawValue)
                    .accessibilityAddTraits(raw == theme.rawValue ? .isSelected : [])
            }
        }.themedScreen().navigationTitle("App theme").navigationBarTitleDisplayMode(.inline)
    }
}
