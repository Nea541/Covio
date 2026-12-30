import AppKit
import SwiftUI

/// Shared sizing for compact grouped forms presented from Monitor cards.
@MainActor
enum MonitorPopoverMetrics {
    static let width: CGFloat = 460
    static let minimumHeight: CGFloat = 420
    static let maximumHeight: CGFloat = 660

    static func height(override: CGFloat? = nil) -> CGFloat {
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 800
        let available = max(minimumHeight, screenHeight - 120)
        let proposed = override.map { min($0, available) } ?? available
        return min(maximumHeight, max(minimumHeight, proposed))
    }
}

/// Compact popover header used by the Power, Screen, Fan, and read-only fallback forms.
struct MonitorPopoverHeader: View {
    let systemImage: String
    let title: String
    var subtitle: String? = nil
    let tint: Color
    let closeLabel: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: MacTheme.space2) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(MacTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(MacTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: MacTheme.space2)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.callout.weight(.medium))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .frame(width: 28, height: 28)
            .keyboardShortcut(.cancelAction)
            .help(closeLabel)
            .accessibilityLabel(closeLabel)
        }
        .padding(.horizontal, MacTheme.space5)
        .padding(.vertical, MacTheme.space3)
    }
}

/// Keep system group backgrounds and row separators inside the native popover.
struct MonitorPopoverForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form { content() }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.automatic)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Inline form-footer notice. The icon and text carry the state without relying on color alone.
struct MonitorFormNotice: View {
    let message: String
    var kind: MacAlertKind = .info

    var body: some View {
        Label {
            Text(message)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
        }
        .foregroundStyle(kind.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch kind {
        case .info:
            "info.circle"
        case .warning:
            "exclamationmark.triangle"
        case .error:
            "exclamationmark.triangle.fill"
        case .success:
            "checkmark.circle.fill"
        }
    }
}

/// Single-selection controls with equal hit areas, including for short localized labels.
struct MonitorChoices<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    let symbol: (Option) -> String
    var accent: Color = .accentColor
    var vertical = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    if !selected { selection = option }
                } label: {
                    let layout = vertical
                        ? AnyLayout(VStackLayout(spacing: 5))
                        : AnyLayout(HStackLayout(spacing: 5))
                    layout {
                        Image(systemName: selected && differentiate ? "checkmark.circle.fill" : symbol(option))
                            .font(vertical ? .system(size: 17) : .body)
                            .accessibilityHidden(true)
                        Text(title(option))
                            .font(.callout.weight(selected ? .semibold : .regular))
                            .lineLimit(vertical ? 2 : 1)
                            .minimumScaleFactor(0.85)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(selected ? (scheme == .dark ? Color.primary : accent) : Color.secondary)
                    .frame(maxWidth: .infinity, minHeight: vertical ? 54 : 32)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(scheme == .dark ? Color.white.opacity(0.16) : Color.white)
                                .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: selection)
    }
}

/// A read-only dial. The enclosing metric supplies the text alternative.
struct MonitorDial<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fraction: Double?
    let color: Color
    var thickness: CGFloat = 7
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: thickness)
            if let fraction, fraction.isFinite {
                Circle()
                    .trim(from: 0, to: min(1, max(0, fraction)))
                    .stroke(
                        AngularGradient(colors: [color.opacity(0.65), color, color], center: .center),
                        style: StrokeStyle(lineWidth: thickness, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: fraction)
            }
            content()
        }
        .padding(thickness / 2)
        .aspectRatio(1, contentMode: .fit)
    }
}
