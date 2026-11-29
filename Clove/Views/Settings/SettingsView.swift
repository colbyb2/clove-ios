import SwiftUI

struct SettingsView: View {
    @State private var viewModel = UserSettingsViewModel()
    @State private var router = SettingsRouter()
    @State private var searchText = ""
    @State private var includeStoppedMedications = false

    var body: some View {
        @Bindable var navigation = router
        let highlight = navigation.highlight

        NavigationStack(path: $navigation.path) {
            settingsForm
                .navigationTitle("Settings")
                .navigationDestination(for: SettingsRoute.self) { route in
                    SettingsRouteScreen(route: route)
                }
                .searchable(
                    text: $searchText,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search settings"
                )
        }
        .environment(viewModel)
        .environment(\.settingsRouter, router)
        .environment(\.settingsHighlight, highlight)
        .onAppear {
            viewModel.load()
            refreshStoppedMedications()
        }
        .onChange(of: searchText) { _, _ in
            refreshStoppedMedications()
        }
        .task(id: highlight?.token) {
            guard highlight != nil else { return }
            try? await Task.sleep(for: .milliseconds(2200))
            guard !Task.isCancelled else { return }
            router.highlight = nil
        }
    }

    private var settingsForm: some View {
        Form {
            if SettingsSearch.normalize(searchText).isEmpty {
                rootSections
            } else {
                searchContent
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var rootSections: some View {
        Section {
            ForEach(SettingsCatalog.rootEntries) { entry in
                if let route = entry.navigationPath.first {
                    NavigationLink(value: route) {
                        SettingsLinkLabel(
                            icon: entry.icon,
                            color: entry.tint.color,
                            title: entry.title,
                            detail: entry.detail
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var searchContent: some View {
        let results = SettingsSearch.results(
            for: searchText,
            includeStoppedMedications: includeStoppedMedications
        )
        if results.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No settings match")
                        .font(.headline)
                        .foregroundStyle(CloveColors.primaryText)
                    Text("Or try one of these.")
                        .font(.subheadline)
                        .foregroundStyle(CloveColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }

            Section("Common settings") {
                ForEach(SettingsCatalog.commonDestinations) { entry in
                    searchResultButton(entry)
                }
            }
        } else {
            ForEach(SettingsSearch.grouped(results)) { group in
                Section(group.section.title) {
                    ForEach(group.entries) { entry in
                        searchResultButton(entry)
                    }
                }
            }
        }
    }

    private func searchResultButton(_ entry: SettingsCatalogEntry) -> some View {
        Button {
            open(entry)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: entry.icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(entry.tint.color)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .font(.body)
                        .foregroundStyle(CloveColors.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(entry.section.title)
                        .font(.caption)
                        .foregroundStyle(CloveColors.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.title), \(entry.section.title)")
        .accessibilityHint("Opens this setting and highlights the match")
    }

    private func open(_ entry: SettingsCatalogEntry) {
        router.show(entry)
        searchText = ""
    }

    private func refreshStoppedMedications() {
        includeStoppedMedications = !CurrentMedicationActivityStatus().stoppedMedications().isEmpty
    }
}

#Preview {
    SettingsView()
}
