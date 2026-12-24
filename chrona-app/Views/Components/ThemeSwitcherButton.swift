import SwiftUI

struct ThemeSwitcherButton: View {
    @Binding var appearanceMode: AppearanceMode
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Menu {
            Section("Appearance") {
                ForEach(AppearanceMode.allCases) { mode in
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            appearanceMode = mode
                        }
                    } label: {
                        if appearanceMode == mode {
                            Label(mode.title, systemImage: "checkmark")
                        } else {
                            Label(mode.title, systemImage: mode.symbolName)
                        }
                    }
                }
            }

            Divider()

            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    appearanceMode = appearanceMode.toggled(from: colorScheme)
                }
            } label: {
                let target = appearanceMode.toggled(from: colorScheme)
                Label("Switch to \(target.title)", systemImage: target.symbolName)
            }
        } label: {
            Image(systemName: colorScheme == .dark ? "moon.fill" : "sun.max.fill")
                .symbolRenderingMode(.hierarchical)
                .accessibilityLabel("Appearance mode")
        }
        .help("Switch Light or Dark appearance")
    }
}
