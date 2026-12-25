import SwiftUI

#if os(iOS) || os(tvOS) || os(visionOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

extension Color {
    private static func adaptive(
        light: (Double, Double, Double),
        dark: (Double, Double, Double)
    ) -> Color {
        #if os(iOS) || os(tvOS) || os(visionOS)
        return Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1.0)
        })
        #elseif os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1.0)
        })
        #else
        return Color(red: dark.0, green: dark.1, blue: dark.2)
        #endif
    }

    /// Primary Cerulean Blue sampled and contrast-tuned from the Glass Dial icon (#43A6E1).
    static var appAccent: Color {
        adaptive(
            light: (0.114, 0.510, 0.780), // #1D82C7
            dark: (0.306, 0.706, 0.941)   // #4EB4F0
        )
    }

    /// Secondary Aqua-Teal sampled and contrast-tuned from the Glass Dial icon (#9FE8EA).
    static var appSecondaryAccent: Color {
        adaptive(
            light: (0.090, 0.620, 0.643), // #179EA4
            dark: (0.431, 0.878, 0.890)   // #6EE0E3
        )
    }

    /// Deep Slate Blue complementing the cerulean/aqua dial for final-out & overnight states.
    static var appDeepBlue: Color {
        adaptive(
            light: (0.239, 0.424, 0.659), // #3D6CA8
            dark: (0.478, 0.659, 0.890)   // #7AA8E3
        )
    }

    /// Soft glacier ice tint directly echoing the glass dial highlights (#CFE9F6).
    static var appIceTint: Color {
        adaptive(
            light: (0.812, 0.914, 0.965), // #CFE9F6
            dark: (0.114, 0.204, 0.275)   // #1D3446
        )
    }

    /// Luminous glacier canvas echoing the icon backdrop (#F7FBFE → #E3EFF8) in Light, deep ocean slate in Dark.
    static var appCanvasBackground: Color {
        #if os(watchOS)
        Color.clear
        #else
        adaptive(
            light: (0.945, 0.969, 0.988), // #F1F7FC
            dark: (0.039, 0.075, 0.102)   // #0A131A
        )
        #endif
    }

    /// Elevated crisp card surface for the content layer (non-glass, following Liquid Glass HIG).
    static var appCardBackground: Color {
        #if os(watchOS)
        Color.secondary.opacity(0.14)
        #else
        adaptive(
            light: (1.000, 1.000, 1.000), // #FFFFFF
            dark: (0.071, 0.118, 0.157)   // #121E28
        )
        #endif
    }

    /// Subtle glacier-tinted inner surface inside cards (e.g., metric tiles, timeline rows).
    static var appSubtleFill: Color {
        #if os(watchOS)
        Color.secondary.opacity(0.10)
        #else
        adaptive(
            light: (0.902, 0.949, 0.980), // #E6F2FA
            dark: (0.098, 0.157, 0.208)   // #192835
        )
        #endif
    }

    /// Clear sea-emerald positive balance harmonizing with the cerulean + aqua palette.
    static var appPositive: Color {
        adaptive(
            light: (0.071, 0.604, 0.471), // #129A78
            dark: (0.235, 0.839, 0.686)   // #3CD6AF
        )
    }

    static var appNegative: Color {
        adaptive(
            light: (0.863, 0.231, 0.290), // #DC3B4A
            dark: (0.973, 0.443, 0.494)   // #F8717E
        )
    }

    static var appWarning: Color {
        adaptive(
            light: (0.851, 0.467, 0.024), // #D97706
            dark: (0.961, 0.620, 0.043)   // #F59E0B
        )
    }
}

struct AppCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.appCardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.appIceTint.opacity(0.85), lineWidth: 1)
            )
    }
}

extension View {
    func appCard(cornerRadius: CGFloat = 20, padding: CGFloat = 16) -> some View {
        modifier(AppCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
