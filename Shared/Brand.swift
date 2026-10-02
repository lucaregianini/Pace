import SwiftUI
import UIKit

extension Color {
    /// Pace teal. Deep in light mode so white text on it meets 4.5:1 (#00796E); bright in dark mode (#2ED3BE).
    static let brand = Color(UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.18, green: 0.83, blue: 0.75, alpha: 1)
            : UIColor(red: 0.0, green: 0.475, blue: 0.43, alpha: 1)
    })

    /// Secondary brand hue used in gradients (ocean blue).
    static let brandDeep = Color(red: 0.08, green: 0.35, blue: 0.78)

    static var brandGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.10, green: 0.79, blue: 0.69), Color(red: 0.05, green: 0.55, blue: 0.70), brandDeep],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Text/icon color placed on a solid `brand` fill.
    static let onBrand = Color(UIColor { t in t.userInterfaceStyle == .dark ? .black : .white })
}
