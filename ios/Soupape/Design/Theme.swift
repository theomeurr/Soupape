import SwiftUI

/// Une seule famille de couleurs : l'encre de l'icône, l'orange de l'aiguille,
/// et trois voyants (rouge, ambre, vert) réservés aux états.
enum Theme {
    static let ink = Color(light: 0x201D19, dark: 0xF4F1EC)
    static let canvas = Color(light: 0xF0EFED, dark: 0x0F0D0B)
    static let card = Color(light: 0xFFFFFF, dark: 0x1D1A17)
    static let cluster = Color(light: 0x201D19, dark: 0x262220)
    static let needle = Color(light: 0xF4511E, dark: 0xFF6A3A)

    /// Sur le combiné, le fond est toujours sombre.
    enum OnCluster {
        static let primary = Color(hex: 0xF7F5F2)
        static let secondary = Color(hex: 0xF7F5F2).opacity(0.62)
        static let track = Color(hex: 0xF7F5F2).opacity(0.18)
        static let needle = Color(hex: 0xFF6A3A)
    }
}

extension DueStatus {
    var color: Color {
        switch self {
        case .overdue: Color(light: 0xC9281C, dark: 0xFF6B5E)
        case .soon: Color(light: 0x9A6200, dark: 0xFFB938)
        case .ok: Color(light: 0x1B7F49, dark: 0x4CC982)
        }
    }

    /// Variante lisible sur le combiné sombre.
    var lamp: Color {
        switch self {
        case .overdue: Color(hex: 0xFF6B5E)
        case .soon: Color(hex: 0xFFB938)
        case .ok: Color(hex: 0x4CC982)
        }
    }

    var symbol: String {
        switch self {
        case .overdue: "exclamationmark.triangle.fill"
        case .soon: "clock.fill"
        case .ok: "checkmark.circle.fill"
        }
    }

    var label: String {
        switch self {
        case .overdue: "En retard"
        case .soon: "Bientôt"
        case .ok: "À jour"
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Font {
    /// Chiffres larges, façon compteur.
    static func figure(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, weight: weight).width(.expanded).monospacedDigit()
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case light = "Clair", dark = "Sombre", system = "Automatique"
    var id: Self { self }
    var scheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }
}
