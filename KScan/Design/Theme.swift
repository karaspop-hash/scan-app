import SwiftUI
import UIKit

// Every colour, size and space in the app comes from here. The rules are in docs/DESIGN.md.

extension UIColor {
    fileprivate convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Palette {
    static let background = Color.black
    static let text = Color.white
    static let secondText = Color(uiColor: UIColor(hex: 0xC3CAD1))
    static let overCamera = Color(uiColor: UIColor(hex: 0xD5DADF))
    static let line = Color.white.opacity(0.18)
    static let width = Color(uiColor: UIColor(hex: 0xFF8B7A))
    static let height = Color(uiColor: UIColor(hex: 0x5FE3A1))
    static let depth = Color(uiColor: UIColor(hex: 0x56DDE8))
    static let warning = Color(uiColor: UIColor(hex: 0xFFB829))
    static let delete = Color(uiColor: UIColor(hex: 0xFF8578))
}

/// The two lights a scan is lit with. The first also fills its main button.
enum Tint: String, Codable, CaseIterable {
    case ember, amber, leaf, rose, lagoon, scanning

    var mainUI: UIColor {
        switch self {
        case .ember: UIColor(hex: 0xFF7A4D)
        case .amber: UIColor(hex: 0xFFC247)
        case .leaf: UIColor(hex: 0x4FE88F)
        case .rose: UIColor(hex: 0xFF7D9C)
        case .lagoon: UIColor(hex: 0x35E0D0)
        case .scanning: UIColor(hex: 0x37F5C4)
        }
    }

    var secondUI: UIColor {
        switch self {
        case .ember: UIColor(hex: 0x2EE6C8)
        case .amber: UIColor(hex: 0xFF5C7A)
        case .leaf: UIColor(hex: 0xFFB52E)
        case .rose: UIColor(hex: 0x4FE88F)
        case .lagoon, .scanning: UIColor(hex: 0xFF7A4D)
        }
    }

    var main: Color { Color(uiColor: mainUI) }
    var second: Color { Color(uiColor: secondUI) }

    /// The scan colour nearest to the object's own. Greys have no colour of their own, so they get ember.
    static func nearest(red: Double, green: Double, blue: Double) -> Tint {
        var hue: CGFloat = 0, saturation: CGFloat = 0
        UIColor(red: red, green: green, blue: blue, alpha: 1).getHue(&hue, saturation: &saturation, brightness: nil, alpha: nil)
        guard saturation > 0.15 else { return .ember }
        let choices: [Tint] = [.ember, .amber, .leaf, .rose, .lagoon]
        return choices.min { distance($0, hue) < distance($1, hue) } ?? .ember
    }

    private static func distance(_ tint: Tint, _ hue: CGFloat) -> CGFloat {
        var own: CGFloat = 0
        tint.mainUI.getHue(&own, saturation: nil, brightness: nil, alpha: nil)
        let gap = abs(own - hue)
        return min(gap, 1 - gap)
    }
}

enum Space {
    static let hair: CGFloat = 4
    static let tight: CGFloat = 6
    static let small: CGFloat = 10
    static let medium: CGFloat = 14
    static let large: CGFloat = 18
    static let margin: CGFloat = 24
    static let section: CGFloat = 30
    static let control: CGFloat = 44
    static let button: CGFloat = 54
    static let row: CGFloat = 64
    static let rowRadius: CGFloat = 20
}

/// Each role scales with the phone's text size.
enum TypeRole {
    case hero, name, title, cue, heading, row, body, button, note, caption, label

    fileprivate var spec: (size: CGFloat, weight: Font.Weight, style: UIFont.TextStyle, tracking: CGFloat) {
        switch self {
        case .hero: (52, .bold, .largeTitle, -0.8)
        case .name: (40, .bold, .largeTitle, -0.4)
        case .title: (34, .bold, .largeTitle, -0.4)
        case .cue: (28, .bold, .title1, -0.2)
        case .heading: (22, .bold, .title2, 0)
        case .row: (20, .semibold, .title3, 0)
        case .body: (18, .regular, .body, 0)
        case .button: (17, .semibold, .headline, 0)
        case .note: (17, .regular, .body, 0)
        case .caption: (16, .regular, .callout, 0)
        case .label: (14, .semibold, .footnote, 0)
        }
    }
}

private struct TypeStyle: ViewModifier {
    let role: TypeRole
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        let spec = role.spec
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(textSize))
        let size = UIFontMetrics(forTextStyle: spec.style).scaledValue(for: spec.size, compatibleWith: traits)
        content
            .font(.system(size: size, weight: spec.weight).monospacedDigit())
            .tracking(spec.tracking)
    }
}

extension View {
    func type(_ role: TypeRole) -> some View { modifier(TypeStyle(role: role)) }
}

extension Animation {
    /// The one spring everything uses: half a second, no bounce.
    static let glide = Animation.spring(duration: 0.5, bounce: 0)
}

/// Vibrations, which the user can turn off in Settings.
@MainActor enum Haptics {
    static let key = "vibration"
    private static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    static func lock() { if on { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() } }
    static func tick() { if on { UISelectionFeedbackGenerator().selectionChanged() } }
    static func warn() { if on { UINotificationFeedbackGenerator().notificationOccurred(.warning) } }
    static func done() { if on { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
}
