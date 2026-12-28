import SwiftUI

enum Theme {
    static let accent = Color(red: 0.30, green: 0.86, blue: 1.00)
    static let close = Color(red: 1.00, green: 0.30, blue: 0.26)
    static let near = Color(red: 1.00, green: 0.68, blue: 0.10)
    static let far = Color(red: 0.25, green: 0.88, blue: 0.55)
    static let outOfRange = Color.white.opacity(0.45)
    static let panelStroke = Color.white.opacity(0.18)
    /// Solid rather than blurred: text stays readable over any scene, and the GPU isn't re-blurring video.
    static let panel = Color(red: 0.05, green: 0.07, blue: 0.10).opacity(0.86)
    static let control = Color.white.opacity(0.14)

    /// Red when very close, amber in the middle, green near the edge of range, grey beyond it.
    static func proximityColor(_ distance: Float?, range: Float) -> Color {
        guard let distance else { return outOfRange }
        guard distance <= range else { return outOfRange }
        let fraction = distance / max(range, 0.1)
        if fraction < 0.34 { return close }
        if fraction < 0.67 { return near }
        return far
    }

    static func rounded(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        .system(style, design: .rounded).weight(weight)
    }
}

/// Dark, high-contrast card used for the floating controls.
struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat = 28

    func body(content: Content) -> some View {
        content
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Theme.panelStroke))
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 28) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius))
    }
}
