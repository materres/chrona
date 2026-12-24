import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var subtitle: String {
        switch self {
        case .system: "Match device"
        case .light: "Bright surface"
        case .dark: "Dim surface"
        }
    }

    var symbolName: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// Cycles cleanly between light and dark (if currently system, jumps to dark or light opposite current).
    func toggled(from currentScheme: ColorScheme) -> AppearanceMode {
        switch self {
        case .light: .dark
        case .dark: .light
        case .system: currentScheme == .dark ? .light : .dark
        }
    }
}
