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
                .font(.title3.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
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
        Divider()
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
