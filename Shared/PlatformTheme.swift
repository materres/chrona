import SwiftUI

#if os(iOS) || os(tvOS) || os(visionOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

extension Color {
    private enum DarkGroupedSurface {
        case canvas
        case card
        case subtleFill
    }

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

    private static func groupedSurface(
        light: (Double, Double, Double),
        macDark: (Double, Double, Double),
        role: DarkGroupedSurface
    ) -> Color {
        #if os(iOS) || os(tvOS) || os(visionOS)
        return Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                switch role {
                case .canvas:
                    return UIColor.systemGroupedBackground.resolvedColor(with: traits)
                case .card:
                    return UIColor.secondarySystemGroupedBackground.resolvedColor(with: traits)
                case .subtleFill:
                    return UIColor.tertiarySystemGroupedBackground.resolvedColor(with: traits)
                }
            }
            return UIColor(red: light.0, green: light.1, blue: light.2, alpha: 1.0)
        })
        #elseif os(macOS)
        return adaptive(light: light, dark: macDark)
        #else
        return Color(red: macDark.0, green: macDark.1, blue: macDark.2)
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

    /// WCAG AA white-label fill variants for solid buttons, selected pills, and active chips.
    static var appAccentFill: Color {
        adaptive(
            light: (0.114, 0.510, 0.780), // #1D82C7
            dark: (0.102, 0.494, 0.761)   // #1A7EC2
        )
    }

    static var appSecondaryAccentFill: Color {
        adaptive(
            light: (0.075, 0.545, 0.565), // #138B90
            dark: (0.075, 0.525, 0.549)   // #13868C
        )
    }

    static var appWarningFill: Color {
        adaptive(
            light: (0.788, 0.416, 0.016), // #C96A04
            dark: (0.765, 0.400, 0.020)   // #C36605
        )
    }

    static var appDeepBlueFill: Color {
        adaptive(
            light: (0.208, 0.369, 0.588), // #355E96
            dark: (0.216, 0.384, 0.612)   // #37629C
        )
    }

    /// Soft glacier ice tint echoing the glass dial highlights in Light, neutral elevated tint in Dark.
    static var appIceTint: Color {
        adaptive(
            light: (0.812, 0.914, 0.965), // #CFE9F6
            dark: (0.149, 0.149, 0.161)   // #262629
        )
    }

    /// Subtle hairline border separating elevated cards cleanly in both appearances.
    static var appCardBorder: Color {
        #if os(watchOS)
        Color.white.opacity(0.10)
        #elseif os(iOS) || os(tvOS) || os(visionOS)
        Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(white: 1.0, alpha: traits.accessibilityContrast == .high ? 0.18 : 0.07)
            }
            return UIColor(red: 0.812, green: 0.914, blue: 0.965, alpha: 0.85)
        })
        #elseif os(macOS)
        Color(nsColor: NSColor(name: nil) { appearance in
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                return NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
            }
            return NSColor(srgbRed: 0.812, green: 0.914, blue: 0.965, alpha: 0.85)
        })
        #endif
    }

    /// Root canvas surface: soft glacier tint in Light, native OLED black (#000000) / elevated dark sheet in Dark.
    static var appCanvasBackground: Color {
        #if os(watchOS)
        Color.clear
        #else
        groupedSurface(
            light: (0.949, 0.965, 0.980), // #F2F6FA
            macDark: (0.086, 0.086, 0.094), // #161618
            role: .canvas
        )
        #endif
    }

    /// Level-1 elevated card surface: white in Light, semantic secondarySystemGroupedBackground in Dark.
    static var appCardBackground: Color {
        #if os(watchOS)
        Color.secondary.opacity(0.14)
        #else
        groupedSurface(
            light: (1.000, 1.000, 1.000), // #FFFFFF
            macDark: (0.133, 0.133, 0.145), // #222225
            role: .card
        )
        #endif
    }

    /// Level-2 nested surface inside cards (e.g., metric tiles, timeline rows, chips).
    static var appSubtleFill: Color {
        #if os(watchOS)
        Color.secondary.opacity(0.10)
        #else
        groupedSurface(
            light: (0.914, 0.949, 0.976), // #E9F2F9
            macDark: (0.184, 0.184, 0.200), // #2F2F33
            role: .subtleFill
        )
        #endif
    }

    /// Elevated neutral dark charcoal gradient stops for WidgetKit containers.
    static var appWidgetBackgroundStart: Color {
        adaptive(
            light: (0.953, 0.973, 0.992), // #F3F8FD
            dark: (0.118, 0.118, 0.125)   // #1E1E20
        )
    }

    static var appWidgetBackgroundEnd: Color {
        adaptive(
            light: (0.886, 0.941, 0.980), // #E2F0FA
            dark: (0.086, 0.086, 0.094)   // #161618
        )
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
                    .strokeBorder(Color.appCardBorder, lineWidth: 1)
            )
    }
}

extension View {
    func appCard(cornerRadius: CGFloat = 20, padding: CGFloat = 16) -> some View {
        modifier(AppCardModifier(cornerRadius: cornerRadius, padding: padding))
    }

    @ViewBuilder
    func appGroupedScrollBackground() -> some View {
        #if os(watchOS)
        self
        #else
        self
            .scrollContentBackground(.hidden)
            .background(Color.appCanvasBackground)
        #endif
    }
}
