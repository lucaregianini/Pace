import SwiftUI
import UIKit

extension Color {
    /// Pace orange. Darker in light mode so white text on it meets 4.5:1; brighter in dark mode for legibility on black.
    static let brand = Color(UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.45, blue: 0.18, alpha: 1)
            : UIColor(red: 0.82, green: 0.24, blue: 0.0, alpha: 1)
    })

    /// Text/icon color placed on a solid `brand` fill.
    static let onBrand = Color(UIColor { t in t.userInterfaceStyle == .dark ? .black : .white })
}
