import SwiftUI

#if os(macOS)
import AppKit
#endif

extension Color {
    /// Clean grouped background surface that adapts gracefully to Light and Dark modes on all platforms.
    static var appCanvasBackground: Color {
        #if os(iOS) || os(tvOS)
        Color(.systemGroupedBackground)
        #elseif os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color.clear
        #endif
    }

    /// Elevated card surface for the content layer (non-glass, following Liquid Glass HIG).
    static var appCardBackground: Color {
        #if os(iOS) || os(tvOS)
        Color(.secondarySystemGroupedBackground)
        #elseif os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color.secondary.opacity(0.14)
        #endif
    }

    /// Subtle inner surface inside cards (e.g., metric tiles, timeline rows).
    static var appSubtleFill: Color {
        #if os(iOS) || os(tvOS)
        Color(.tertiarySystemGroupedBackground)
        #elseif os(macOS)
        Color(nsColor: .underPageBackgroundColor).opacity(0.55)
        #else
        Color.secondary.opacity(0.10)
        #endif
    }

    static var appPositive: Color {
        Color.green
    }

    static var appNegative: Color {
        Color.red
    }

    static var appWarning: Color {
        Color.orange
    }

    static var appAccent: Color {
        Color(red: 0.0, green: 0.49, blue: 0.55)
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
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
    }
}

extension View {
    func appCard(cornerRadius: CGFloat = 20, padding: CGFloat = 16) -> some View {
        modifier(AppCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
