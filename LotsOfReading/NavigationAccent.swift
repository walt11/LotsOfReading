import SwiftUI

/// System back indicators use a fixed foreground on newer iOS versions.
/// An explicit label keeps navigation controls in sync with the chosen accent.
struct AccentBackNavigation: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden()
            .toolbar(removing: .sidebarToggle)
            .readingBackGesture { dismiss() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.backward")
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                    }
                    .accessibilityLabel("Back")
                }
            }
    }
}

private struct ReadingBackGesture: ViewModifier {
    let action: () -> Void
    @State private var frame = CGRect.zero
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .simultaneousGesture(DragGesture(minimumDistance: 24, coordinateSpace: .global).onEnded { value in
                guard !frame.isEmpty,
                      value.startLocation.x >= frame.minX,
                      value.startLocation.x <= frame.minX + 24,
                      value.translation.width > 80,
                      value.translation.width > abs(value.translation.height) * 2 else { return }
                action()
            })
    }
}

extension View {
    func accentedBackNavigation() -> some View { modifier(AccentBackNavigation()) }

    /// Measure the visible screen edge after rotation or resizing.
    func readingBackGesture(perform action: @escaping () -> Void) -> some View {
        modifier(ReadingBackGesture(action: action))
    }
}
