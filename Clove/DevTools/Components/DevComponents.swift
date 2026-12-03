#if DEBUG
import SwiftUI

// MARK: - Shared design language for every Dev Menu screen.
//
// Build section screens from these pieces so the whole menu looks the same:
//
//     DevScreen("Onboarding & State") {
//         DevGroup("Onboarding", footer: "Optional explanation") {
//             DevActionRow(icon: "arrow.uturn.backward", tint: .orange, title: "Replay onboarding") { … }
//             DevToggleRow(icon: "bolt", tint: .yellow, title: "Some flag", isOn: $flag)
//         }
//     }
//
// Rows inside a DevGroup get dividers automatically. Use `DevMenu.shared.run(_:reloadsApp:work:)`
// for any action that writes data, so the user sees progress, a result banner, and a refreshed app.

enum DevStyle {
    static let cornerRadius: CGFloat = 16
    static let rowMinHeight: CGFloat = 52
    static let iconSize: CGFloat = 30
    static let groupSpacing: CGFloat = 22
    static let horizontalPadding: CGFloat = 16

    static var cardBackground: Color { CloveColors.card }
    static var screenBackground: Color { CloveColors.background }
    static var accent: Color { Theme.shared.accent }
}

// MARK: Screen

/// Scrollable screen wrapper with the dev menu background and spacing.
struct DevScreen<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DevStyle.groupSpacing) {
                content
            }
            .padding(.horizontal, DevStyle.horizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(DevStyle.screenBackground.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Group

/// A titled card that stacks rows with hairline dividers between them.
struct DevGroup<Content: View>: View {
    let title: String?
    let footer: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(CloveColors.secondaryText)
                    .padding(.horizontal, 4)
            }
            VStack(spacing: 0) {
                _VariadicView.Tree(DevDividedLayout()) { content }
            }
            .background(DevStyle.cardBackground, in: RoundedRectangle(cornerRadius: DevStyle.cornerRadius, style: .continuous))
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

private struct DevDividedLayout: _VariadicView_MultiViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        ForEach(children) { child in
            child
            if child.id != last {
                Divider().padding(.leading, DevStyle.iconSize + 28)
            }
        }
    }
}

// MARK: Card

/// A plain padded card for custom content (sliders, previews, editors).
struct DevCard<Content: View>: View {
    @ViewBuilder var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DevStyle.cardBackground, in: RoundedRectangle(cornerRadius: DevStyle.cornerRadius, style: .continuous))
    }
}

// MARK: Icon

struct DevIcon: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = DevStyle.iconSize

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: Rows

/// Tappable action row. Set `confirm` to ask before running (use for destructive actions).
struct DevActionRow: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    var isDestructive: Bool = false
    var confirm: String? = nil
    let action: () -> Void

    @State private var showConfirm = false

    var body: some View {
        Button {
            if confirm != nil { showConfirm = true } else { action() }
        } label: {
            DevRowLabel(icon: icon, tint: tint, title: title, subtitle: subtitle, titleColor: isDestructive ? CloveColors.error : CloveColors.primaryText) {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(CloveColors.secondaryText.opacity(0.5))
            }
        }
        .buttonStyle(DevRowButtonStyle())
        .confirmationDialog(confirm ?? title, isPresented: $showConfirm, titleVisibility: .visible) {
            Button(title, role: isDestructive ? .destructive : nil, action: action)
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// Navigation row that pushes a destination inside the dev menu's NavigationStack.
struct DevLinkRow<Destination: View>: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var destination: () -> Destination

    var body: some View {
        NavigationLink(destination: destination) {
            DevRowLabel(icon: icon, tint: tint, title: title, subtitle: subtitle) {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(CloveColors.secondaryText.opacity(0.5))
            }
        }
        .buttonStyle(DevRowButtonStyle())
    }
}

struct DevToggleRow: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        DevRowLabel(icon: icon, tint: tint, title: title, subtitle: subtitle) {
            Toggle("", isOn: $isOn).labelsHidden().tint(DevStyle.accent)
        }
    }
}

/// Read-only key/value row.
struct DevValueRow: View {
    let icon: String
    let tint: Color
    let title: String
    let value: String

    var body: some View {
        DevRowLabel(icon: icon, tint: tint, title: title) {
            Text(value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(CloveColors.secondaryText)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Labeled slider row for 0...1 style tuning values.
struct DevSliderRow: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double = 0.05
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(format(value))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(DevStyle.accent)
            }
            Slider(value: $value, in: range, step: step).tint(DevStyle.accent)
            if let caption {
                Text(caption).font(.caption).foregroundStyle(CloveColors.secondaryText)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

/// Shared layout for rows: icon, title + subtitle, trailing accessory.
struct DevRowLabel<Trailing: View>: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    var titleColor: Color = CloveColors.primaryText
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            DevIcon(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(titleColor)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .frame(minHeight: DevStyle.rowMinHeight)
        .contentShape(Rectangle())
    }
}

struct DevRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? CloveColors.secondaryText.opacity(0.12) : .clear)
    }
}

// MARK: Chips & stats

struct DevChip: View {
    let title: String
    var icon: String? = nil
    var tint: Color = DevStyle.accent
    var isSelected: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.caption.weight(.semibold)) }
            Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .foregroundStyle(isSelected ? .white : tint)
        .background(
            Capsule().fill(isSelected ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(tint.opacity(0.12)))
        )
    }
}

struct DevStatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(CloveColors.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(CloveColors.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Banner & busy overlay

struct DevBannerView: View {
    let banner: DevBanner

    private var tint: Color {
        switch banner.style {
        case .success: CloveColors.success
        case .failure: CloveColors.error
        case .info: CloveColors.info
        }
    }

    private var icon: String {
        switch banner.style {
        case .success: "checkmark.circle.fill"
        case .failure: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(banner.message)
                .font(.subheadline)
                .foregroundStyle(CloveColors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(0.35)))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16)
    }
}

struct DevBusyOverlay: View {
    let label: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(label)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(minWidth: 180)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .transition(.opacity)
    }
}
#endif
