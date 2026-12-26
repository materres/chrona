import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    var subtitle: String {
        switch self {
        case .system: String(localized: "Match device")
        case .light: String(localized: "Bright surface")
        case .dark: String(localized: "Dim surface")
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
