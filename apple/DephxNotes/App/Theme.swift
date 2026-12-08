import SwiftUI
import UIKit

/// The app's colour: buttons, folders, selections and the sidebar highlight all use the chosen
/// theme's accent. Notes and paper are never tinted, so a theme change leaves every page as it is.
enum AppTheme: String, CaseIterable, Identifiable {
    case olive
    case inkBlue
    case graphite
    case clay

    /// Olive and white: the Dephx Notes look.
    static let standard = AppTheme.olive

    var id: String { rawValue }

    var name: String {
        switch self {
        case .olive: return "Olive"
        case .inkBlue: return "Ink Blue"
        case .graphite: return "Graphite"
        case .clay: return "Clay"
        }
    }

    /// Light mode values read at 4.5:1 or better on white. Dark mode values are lighter so they
    /// stay readable on dark backgrounds.
    var accent: Color {
        switch self {
        case .olive: return Self.color(light: 0x5E6B2D, dark: 0xA3B464)
        case .inkBlue: return Self.color(light: 0x2447B8, dark: 0x7A9EFA)
        case .graphite: return Self.color(light: 0x3A3A3C, dark: 0xC7C7CC)
        case .clay: return Self.color(light: 0xA0472A, dark: 0xE58C68)
        }
    }

    private static func color(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255,
                  alpha: 1)
    }
}
