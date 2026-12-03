#if DEBUG
import SwiftUI

/// Top-level sections of the dev menu. Each owns one destination screen.
enum DevSection: String, CaseIterable, Identifiable {
    case dataLab
    case stateTools
    case popupsTips
    case environment
    case inspector

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dataLab: "Data Lab"
        case .stateTools: "Onboarding & State"
        case .popupsTips: "Popups & Tips"
        case .environment: "Time & Flags"
        case .inspector: "Inspector"
        }
    }

    var subtitle: String {
        switch self {
        case .dataLab: "Generate realistic history"
        case .stateTools: "Replay flows, reset app state"
        case .popupsTips: "Trigger any popup, tip, tutorial"
        case .environment: "Fake today, flip feature flags"
        case .inspector: "Counts, raw logs, snapshots"
        }
    }

    var icon: String {
        switch self {
        case .dataLab: "wand.and.stars"
        case .stateTools: "arrow.counterclockwise"
        case .popupsTips: "bubble.left.and.text.bubble.right"
        case .environment: "clock.arrow.2.circlepath"
        case .inspector: "magnifyingglass"
        }
    }

    var tint: Color {
        switch self {
        case .dataLab: .purple
        case .stateTools: .orange
        case .popupsTips: .pink
        case .environment: .teal
        case .inspector: .indigo
        }
    }

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .dataLab: DataLabView()
        case .stateTools: DevStateToolsView()
        case .popupsTips: DevPopupsTipsView()
        case .environment: DevEnvironmentView()
        case .inspector: DevInspectorView()
        }
    }
}

/// Home screen of the developer menu.
struct DevMenuView: View {
    @Environment(DevMenu.self) private var devMenu
    @State private var status = DevDataStatus.empty
    @State private var pendingPreset: DevPreset?

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DevStyle.groupSpacing) {
                    statusCard
                    presetsRow
                    sectionGrid
                    footer
                }
                .padding(.horizontal, DevStyle.horizontalPadding)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
            .background(DevStyle.screenBackground.ignoresSafeArea())
            .navigationTitle("Developer")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        devMenu.reloadApp()
                        devMenu.notify("App reloaded", style: .info)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Reload app")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { devMenu.dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .tint(DevStyle.accent)
        .overlay(alignment: .top) { bannerOverlay }
        .overlay { if let label = devMenu.busyLabel { DevBusyOverlay(label: label) } }
        .animation(.snappy, value: devMenu.busyLabel)
        .animation(.snappy, value: devMenu.banner)
        .onAppear(perform: refreshStatus)
        .onChange(of: devMenu.reloadToken) { _, _ in refreshStatus() }
        .confirmationDialog(
            pendingPreset.map { "Apply “\($0.title)”?" } ?? "",
            isPresented: Binding(get: { pendingPreset != nil }, set: { if !$0 { pendingPreset = nil } }),
            titleVisibility: .visible,
            presenting: pendingPreset
        ) { preset in
            Button("Apply", role: .destructive) { DevPresets.apply(preset) }
            Button("Cancel", role: .cancel) {}
        } message: { preset in
            Text(preset.detail)
        }
    }

    // MARK: Status

    private var statusCard: some View {
        DevCard {
            HStack {
                Label("Current data", systemImage: "cylinder.split.1x2")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CloveColors.secondaryText)
                Spacer()
                Text(Self.buildLabel)
                    .font(.caption.monospaced())
                    .foregroundStyle(CloveColors.secondaryText)
            }
            HStack(spacing: 12) {
                DevStatTile(value: "\(status.loggedDays)", label: "Logged days")
                DevStatTile(value: status.rangeLabel, label: "Range")
                DevStatTile(value: "\(status.activeSymptoms)", label: "Symptoms")
                DevStatTile(value: "\(status.activeMedications)", label: "Meds")
            }
        }
    }

    // MARK: Presets

    private var presetsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("QUICK SETUPS")
                .font(.caption.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(CloveColors.secondaryText)
                .padding(.horizontal, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DevPresets.all) { preset in
                        Button { pendingPreset = preset } label: {
                            DevChip(title: preset.title, icon: preset.icon, tint: preset.tint)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
            }
            .scrollClipDisabled()
        }
    }

    // MARK: Sections

    private var sectionGrid: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(DevSection.allCases) { section in
                NavigationLink {
                    section.destination
                } label: {
                    DevSectionCard(section: section)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var footer: some View {
        Text("Shake the device to open this menu from anywhere (Simulator: ⌃⌘Z). Debug builds only.")
            .font(.caption)
            .foregroundStyle(CloveColors.secondaryText)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private var bannerOverlay: some View {
        if let banner = devMenu.banner {
            DevBannerView(banner: banner)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { devMenu.banner = nil }
                .task(id: banner.id) {
                    try? await Task.sleep(for: .seconds(banner.style == .failure ? 6 : 3))
                    if devMenu.banner?.id == banner.id { devMenu.banner = nil }
                }
        }
    }

    private func refreshStatus() {
        status = DevDataStatus.load()
    }

    private static var buildLabel: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "v\(version) (\(build)) · DEBUG"
    }
}

private struct DevSectionCard: View {
    let section: DevSection

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DevIcon(systemName: section.icon, tint: section.tint, size: 36)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(section.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CloveColors.primaryText)
                Text(section.subtitle)
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .background(DevStyle.cardBackground, in: RoundedRectangle(cornerRadius: DevStyle.cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: DevStyle.cornerRadius, style: .continuous))
    }
}
#endif
