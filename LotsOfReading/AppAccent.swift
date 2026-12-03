import SwiftUI
import UIKit

enum AppAccent {
    static let defaultHex = "#007AFF"
    static func normalizedHex(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let value = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard value.count == 6, value.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }) else { return defaultHex }
        return "#" + value
    }
    static func color(_ raw: String) -> Color { Color(themeHex: normalizedHex(raw)) }
    static func hex(from color: Color) -> String? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha),
              [red, green, blue].allSatisfy({ $0.isFinite }) else { return nil }
        let bytes = [red, green, blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }
    struct Preset: Identifiable {
        let name: String
        let hex: String
        var darkCheckmark = false
        var id: String { hex }
    }
    static let presets: [Preset] = [
        Preset(name: "Blue", hex: defaultHex),
        Preset(name: "Purple", hex: "#AF52DE"),
        Preset(name: "Pink", hex: "#FF2D55"),
        Preset(name: "Orange", hex: "#FF9500", darkCheckmark: true),
        Preset(name: "Green", hex: "#34C759", darkCheckmark: true),
        Preset(name: "Teal", hex: "#30B0C7", darkCheckmark: true)
    ]
    static func name(_ raw: String) -> String { presets.first { $0.hex == normalizedHex(raw) }?.name ?? "Custom" }
}

struct AccentColorSettingsView: View {
    @AppStorage("accentColorHex") private var raw = AppAccent.defaultHex
    private var selection: Binding<Color> {
        Binding(get: { AppAccent.color(raw) }, set: { if let hex = AppAccent.hex(from: $0) { raw = hex } })
    }
    var body: some View {
        Form {
            Section {
                ColorPicker("Custom color", selection: selection, supportsOpacity: false)
                    .accessibilityIdentifier("Custom accent color")
            } footer: {
                Text("Choose any color for buttons, icons, and article links. Changes apply immediately across all five themes.")
            }.themedRows()
            Section("Quick colors") {
                HStack(spacing: 0) {
                    ForEach(AppAccent.presets) { preset in
                        Button { raw = preset.hex } label: {
                            Circle().fill(AppAccent.color(preset.hex)).frame(width: 28, height: 28)
                                .overlay {
                                    if AppAccent.normalizedHex(raw) == preset.hex {
                                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(preset.darkCheckmark ? Color.black : Color.white)
                                    }
                                }
                                .frame(minWidth: 44, minHeight: 44).frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(preset.name + " accent")
                        .accessibilityAddTraits(AppAccent.normalizedHex(raw) == preset.hex ? .isSelected : [])
                    }
                }
            }.themedRows()
            Section("Preview") {
                HStack(spacing: 24) {
                    Image(systemName: "checkmark.circle")
                    Image(systemName: "star")
                    Image(systemName: "bookmark")
                    Image(systemName: "ellipsis.circle")
                }.font(.title2).foregroundStyle(.tint).padding(.vertical, 8).accessibilityHidden(true)
                Button("Reset to blue") { raw = AppAccent.defaultHex }
                    .disabled(AppAccent.normalizedHex(raw) == AppAccent.defaultHex)
            }.themedRows()
        }
        .themedScreen()
        .navigationTitle("Accent color")
        .navigationBarTitleDisplayMode(.inline)
    }
}
