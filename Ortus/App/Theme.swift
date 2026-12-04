import SwiftUI

/// The web's colours (dark only, as on the web): the one place they are
/// named. Kinds of things keep one colour each across the app: meetings
/// and links accent, focus lime, deadlines and warnings orange, rooms
/// and end-to-end teal, failures and leaving red.
enum Theme {
    static let background = Color(hex: 0x0A0B10)
    static let surface = Color(hex: 0x11131A)
    /// A raised control (a round button, a chip at rest).
    static let surface2 = Color(hex: 0x1D2130)
    static let line = Color(hex: 0x1E2129)
    static let text = Color(hex: 0xECEEF3)
    static let text2 = Color(hex: 0xC3C8D4)
    static let muted = Color(hex: 0x9198A8)
    static let accent = Color(hex: 0x8EA2FF)
    static let teal = Color(hex: 0x4FD1C5)
    static let orange = Color(hex: 0xF5A35C)
    static let lime = Color(hex: 0xC6F06B)
    static let red = Color(hex: 0xFF7A6E)
    /// Others' messages, and one's own.
    static let bubble = Color(hex: 0x171A24)
    static let ownBubble = Color(hex: 0x2B3352)
    /// The floating glass (tab bar, call controls) over the content.
    static let glass = Color(hex: 0x1C1F2C).opacity(0.72)
    static let glassEdge = Color.white.opacity(0.08)

    /// An event's or a waiting thing's colour by its kind.
    static func kind(_ kind: String) -> Color {
        switch kind {
        case "focus", "task": lime
        case "deadline", "approval", "review": orange
        case "room", "mention": teal
        case "comments": text2
        default: accent
        }
    }
}

extension Color {
    /// A colour as the web writes it (0xRRGGBB).
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
