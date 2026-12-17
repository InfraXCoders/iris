import SwiftUI

/// "Pro cinema dark": near-black, glass panels, one red accent (the main action and the active choice), camera
/// numbers in a monospaced face. Frame lines are white; amber means approximate or locked.
enum Theme {
    /// #E5322D: buttons, selected chips, highlights.
    static let accent = Color(red: 0.898, green: 0.196, blue: 0.176)
    /// Light text on the accent's tint (#FFC9C6).
    static let accentSoft = Color(red: 1.0, green: 0.788, blue: 0.776)
    static let frameLine = Color.white
    /// Locked zoom, approximate framing (#FFB020).
    static let locked = Color(red: 1.0, green: 0.69, blue: 0.125)
    static let amber = locked
    /// HUD panels over the camera picture.
    static let panel = Color(red: 0.08, green: 0.08, blue: 0.094).opacity(0.62)
    static let mono = Font.system(.caption, design: .monospaced)

    // Screens
    /// #0A0A0C app background.
    static let background = Color(red: 0.039, green: 0.039, blue: 0.047)
    /// #131316 cards.
    static let surface = Color(red: 0.075, green: 0.075, blue: 0.086)
    /// #1A1A1F controls on cards.
    static let raised = Color(red: 0.102, green: 0.102, blue: 0.122)
    static let hairline = Color.white.opacity(0.08)
    static let text = Color(red: 0.949, green: 0.949, blue: 0.957)
    /// #9A9AA3 secondary text.
    static let secondary = Color(red: 0.604, green: 0.604, blue: 0.639)
    /// #8A8A93 small capitals labels.
    static let label = Color(red: 0.541, green: 0.541, blue: 0.576)
    static let sunGold = Color(red: 1.0, green: 0.69, blue: 0.404)

    // Older names, kept so every screen picks up the new look.
    static let navy = background
    static let card = surface
    static let ink = text
    static let blue = accent
    static let muted = label

    /// "RECENT", "01 CAMERA": small monospaced capitals.
    static func caps(_ size: CGFloat = 11) -> Font { .system(size: size, weight: .medium, design: .monospaced) }
    /// Camera numbers: 35mm, 2.39:1, ISO 800.
    static func number(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

extension View {
    /// Small rounded capsule used for HUD values.
    func hudChip(_ highlighted: Bool = false) -> some View {
        self.font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(highlighted ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(highlighted ? 0 : 0.12), lineWidth: 1))
            .foregroundStyle(.white)
    }

    /// Glass panel over the camera picture.
    func glass(_ radius: CGFloat = 12) -> some View {
        self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    /// A dark card on the app background.
    func card(_ radius: CGFloat = 16) -> some View {
        self.background(Theme.surface, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Theme.hairline, lineWidth: 1))
    }
}

extension Double {
    /// 65.37 -> "65.4°"
    var degreesText: String { String(format: "%.1f°", self) }
}
