import SwiftUI
import UIKit
import XCTest
@testable import DephxNotes

final class ThemeTests: XCTestCase {
    func testOliveIsTheStandardTheme() {
        XCTAssertEqual(AppTheme.standard, .olive)
    }

    /// Buttons and labels are drawn in the accent on white, so every theme must stay readable:
    /// at least 4.5:1, the WCAG AA level for normal text.
    func testEveryLightModeAccentIsReadableOnWhite() {
        let light = UITraitCollection(userInterfaceStyle: .light)
        for theme in AppTheme.allCases {
            let accent = UIColor(theme.accent).resolvedColor(with: light)
            XCTAssertGreaterThanOrEqual(contrast(accent, .white), 4.5, "\(theme.name) is too light on white")
        }
    }

    /// In Dark Mode the accent sits on near-black backgrounds.
    func testEveryDarkModeAccentIsReadableOnBlack() {
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        for theme in AppTheme.allCases {
            let accent = UIColor(theme.accent).resolvedColor(with: dark)
            XCTAssertGreaterThanOrEqual(contrast(accent, .black), 4.5, "\(theme.name) is too dark on black")
        }
    }

    func testThemesKeepTheirStoredNames() {
        // Stored in settings: renaming a case would quietly reset people's choice.
        XCTAssertEqual(AppTheme.allCases.map(\.rawValue), ["olive", "inkBlue", "graphite", "clay"])
    }

    private func contrast(_ a: UIColor, _ b: UIColor) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private func luminance(_ color: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &alpha)
        func linear(_ c: CGFloat) -> Double {
            let c = Double(c)
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}
