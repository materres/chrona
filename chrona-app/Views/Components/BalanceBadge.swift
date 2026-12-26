import SwiftUI

struct BalancePill: View {
    let minutes: Int
    var toleranceApplied: Bool = false
    var compact: Bool = false

    private var tintColor: Color {
        if toleranceApplied || minutes == 0 {
            return .secondary
        }
        return minutes > 0 ? .appPositive : .appNegative
    }

    private var label: String {
        if toleranceApplied {
            return "±00:00"
        }
        return TimeFormatter.signedDuration(minutes)
    }

    var body: some View {
        HStack(spacing: 4) {
            if toleranceApplied {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption2)
            }
            Text(label)
                .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(tintColor)
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, compact ? 4 : 5)
        .background(
            Capsule()
                .fill(tintColor.opacity(0.14))
        )
    }
}

struct CLTNoticeBanner: View {
    let notice: CLTNotice

    private var tint: Color {
        switch notice.severity {
        case .info: .appAccent
        case .warning: .appWarning
        case .critical: .appNegative
        }
    }

    private var symbol: String {
        switch notice.severity {
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 24, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(notice.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(notice.article)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(tint.opacity(0.12)))
                }

                Text(notice.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(tint.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 1)
        )
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let subtitle: String?
    let symbol: String
    let tint: Color
    var isNested: Bool = true

    init(
        title: String,
        value: String,
        subtitle: String? = nil,
        symbol: String,
        tint: Color = .appAccent,
        isNested: Bool = true
    ) {
        self.title = title
        self.value = value
        self.subtitle = subtitle
        self.symbol = symbol
        self.tint = tint
        self.isNested = isNested
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)

            if let subtitle {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isNested ? Color.appSubtleFill : Color.appCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isNested ? Color.clear : Color.appCardBorder, lineWidth: 1)
        )
    }
}

struct DayProgressRing: View {
    let progress: Double
    let tint: Color
    var secondaryTint: Color? = nil
    var lineWidth: CGFloat = 12
    let centerLabel: String
    let centerSublabel: String

    private var clamped: Double {
        min(max(progress, 0), 1)
    }

    var body: some View {
        let endTint = secondaryTint ?? tint

        ZStack {
            Circle()
                .stroke(tint.opacity(0.16), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    AngularGradient(
                        colors: secondaryTint != nil ? [tint, endTint] : [tint.opacity(0.75), tint],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360 * max(clamped, 0.01))
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.snappy(duration: 0.45), value: clamped)

            VStack(spacing: 2) {
                Text(centerLabel)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text(centerSublabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(centerLabel), \(centerSublabel)")
    }
}
