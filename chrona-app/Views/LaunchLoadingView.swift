import SwiftUI

struct LaunchLoadingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var appeared = false
    @State private var ringTrim: CGFloat = 0.18

    var body: some View {
        ZStack {
            Color.appCanvasBackground
                .ignoresSafeArea()

            RadialGradient(
                colors: [
                    Color.appAccent.opacity(0.14),
                    Color.appSecondaryAccent.opacity(0.06),
                    Color.clear
                ],
                center: .center,
                startRadius: 16,
                endRadius: 210
            )
            .frame(width: 420, height: 420)
            .allowsHitTesting(false)

            VStack(spacing: 24) {
                JourneyDialEmblem(
                    appeared: appeared,
                    ringTrim: ringTrim,
                    showsLightShadow: colorScheme == .light
                )
                .frame(width: 124, height: 124)

                VStack(spacing: 6) {
                    Text(verbatim: "Journey")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)

                    Text("Work Hours & CLT Balance")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 10) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.appSubtleFill)
                            .frame(width: 148, height: 4)

                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.appAccent, .appSecondaryAccent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: appeared ? 148 : 28, height: 4)
                    }

                    Text("Loading your workspace…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }
            .padding(24)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(String(localized: "Journey. Loading your workspace…"))
        }
        .onAppear {
            if reduceMotion {
                appeared = true
                ringTrim = 1.0
            } else {
                withAnimation(.spring(response: 0.75, dampingFraction: 0.82)) {
                    appeared = true
                    ringTrim = 1.0
                }
            }
        }
    }
}

private nonisolated struct DialQuadrant: Shape {
    let startAngle: Angle
    let endAngle: Angle

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        path.move(to: center)
        path.addArc(
            center: center,
            radius: radius,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

private struct JourneyDialEmblem: View {
    let appeared: Bool
    let ringTrim: CGFloat
    let showsLightShadow: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.appCardBackground)
                .shadow(
                    color: showsLightShadow ? Color.black.opacity(0.06) : Color.clear,
                    radius: 18,
                    y: 8
                )

            // Signature 4-quadrant dial face echoing AppIcon
            ZStack {
                DialQuadrant(startAngle: .degrees(180), endAngle: .degrees(270))
                    .fill(Color.appAccent.opacity(0.28))
                DialQuadrant(startAngle: .degrees(270), endAngle: .degrees(360))
                    .fill(Color.appSubtleFill.opacity(0.65))
                DialQuadrant(startAngle: .degrees(0), endAngle: .degrees(90))
                    .fill(Color.appSecondaryAccent.opacity(0.26))
                DialQuadrant(startAngle: .degrees(90), endAngle: .degrees(180))
                    .fill(Color.appSubtleFill.opacity(0.65))
            }
            .frame(width: 100, height: 100)
            .clipShape(Circle())

            // 12 radial tick marks
            ForEach(0..<12, id: \.self) { index in
                let isCardinal = index.isMultiple(of: 3)
                Capsule()
                    .fill(isCardinal ? Color.primary.opacity(0.85) : Color.secondary.opacity(0.45))
                    .frame(width: isCardinal ? 3 : 1.5, height: isCardinal ? 9 : 5)
                    .offset(y: -41)
                    .rotationEffect(.degrees(Double(index) * 30))
            }

            // Sweeping outer progress ring
            Circle()
                .stroke(Color.appCardBorder, lineWidth: 4.5)
                .frame(width: 114, height: 114)

            Circle()
                .trim(from: 0, to: ringTrim)
                .stroke(
                    AngularGradient(
                        colors: [.appAccent, .appSecondaryAccent, .appAccent],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                )
                .frame(width: 114, height: 114)
                .rotationEffect(.degrees(-90))

            // Hour & minute hands
            Capsule()
                .fill(Color.primary)
                .frame(width: 4, height: 24)
                .offset(y: -10)
                .rotationEffect(.degrees(appeared ? -52 : -90))

            Capsule()
                .fill(Color.appAccent)
                .frame(width: 3.5, height: 34)
                .offset(y: -15)
                .rotationEffect(.degrees(appeared ? 58 : 0))

            // Center cap
            Circle()
                .fill(Color.appAccentFill)
                .frame(width: 10, height: 10)
            Circle()
                .fill(Color.white)
                .frame(width: 4, height: 4)

            // Outer hairline glass bezel
            Circle()
                .strokeBorder(Color.appCardBorder, lineWidth: 1.5)
        }
    }
}

#Preview("Launch - Light") {
    LaunchLoadingView()
        .preferredColorScheme(.light)
}

#Preview("Launch - Dark") {
    LaunchLoadingView()
        .preferredColorScheme(.dark)
}
