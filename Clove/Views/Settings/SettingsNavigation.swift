import SwiftUI

struct SettingsHighlight: Equatable {
    let anchor: SettingsAnchor
    let token: UUID
    let label: String
}

@Observable
final class SettingsRouter {
    var path: [SettingsRoute] = []
    var highlight: SettingsHighlight?

    func show(_ entry: SettingsCatalogEntry) {
        highlight = SettingsHighlight(anchor: entry.highlight, token: UUID(), label: entry.title)
        path = entry.navigationPath
    }
}

private struct SettingsRouterKey: EnvironmentKey {
    static let defaultValue: SettingsRouter? = nil
}

private struct SettingsHighlightKey: EnvironmentKey {
    static let defaultValue: SettingsHighlight? = nil
}

extension EnvironmentValues {
    var settingsRouter: SettingsRouter? {
        get { self[SettingsRouterKey.self] }
        set { self[SettingsRouterKey.self] = newValue }
    }

    var settingsHighlight: SettingsHighlight? {
        get { self[SettingsHighlightKey.self] }
        set { self[SettingsHighlightKey.self] = newValue }
    }
}

extension SettingsTint {
    var color: Color {
        switch self {
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .green: .green
        case .orange: .orange
        case .red: .red
        case .accent: Theme.shared.accent
        case .teal: .teal
        case .yellow: .yellow
        case .gray: .gray
        case .indigo: .indigo
        }
    }
}

struct SettingsLinkLabel: View {
    let icon: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(CloveColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}

private struct SettingsHighlightModifier: ViewModifier {
    let anchors: Set<SettingsAnchor>
    let label: String

    @Environment(\.settingsHighlight) private var highlight

    private var token: UUID? {
        guard let highlight, anchors.contains(highlight.anchor) else { return nil }
        return highlight.token
    }

    func body(content: Content) -> some View {
        content.highlightFlash(token: token, label: label)
    }
}

/// Briefly outlines a view each time `token` changes to a new non-nil value, then fades.
/// Shared by Settings search and tip "Show me" destinations outside Settings.
private struct HighlightFlashModifier: ViewModifier {
    let token: UUID?
    let label: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var announcedToken: UUID?

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.shared.accent.opacity(shown ? 0.16 : 0))
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.shared.accent.opacity(shown ? 0.9 : 0), lineWidth: shown ? 3 : 0)
                    .allowsHitTesting(false)
            }
            .accessibilityAddTraits(shown ? .isSelected : [])
            .accessibilityRemoveTraits(shown ? [] : .isSelected)
            .task(id: token) {
                await flash(token)
            }
    }

    @MainActor
    private func flash(_ token: UUID?) async {
        guard let token else {
            shown = false
            return
        }
        if reduceMotion {
            shown = true
        } else {
            withAnimation(.easeInOut(duration: 0.35)) { shown = true }
        }
        if announcedToken != token {
            announcedToken = token
            AccessibilityNotification.Announcement("\(label), highlighted").post()
        }
        try? await Task.sleep(for: .milliseconds(1500))
        guard !Task.isCancelled else { return }
        if reduceMotion {
            shown = false
        } else {
            withAnimation(.easeOut(duration: 0.45)) { shown = false }
        }
    }
}

extension View {
    func settingsHighlight(_ anchors: SettingsAnchor..., label: String) -> some View {
        modifier(SettingsHighlightModifier(anchors: Set(anchors), label: label))
    }

    func settingsHighlight(_ anchors: Set<SettingsAnchor>, label: String) -> some View {
        modifier(SettingsHighlightModifier(anchors: anchors, label: label))
    }

    /// Flashes the same highlight Settings search uses whenever `token` changes to a new value.
    func highlightFlash(token: UUID?, label: String) -> some View {
        modifier(HighlightFlashModifier(token: token, label: label))
    }
}
