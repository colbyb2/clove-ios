//
//  CloveApp.swift
//  Clove
//
//  Created by Colby Brown on 6/17/25.
//

import SwiftUI
import CoreLocation

@main
struct CloveApp: App {
    @AppStorage(Constants.ONBOARDING_FLAG) var onboardingCompleted: Bool = false
    @AppStorage(Constants.SELECTED_COLOR) var selectedColor = ""
    @State private var appState = AppState()
    @State private var analyticsRollout = AnalyticsRolloutCoordinator.shared

    /// The dependency container for the app
    private let container = DependencyContainer.shared

    var body: some Scene {
        WindowGroup {
            ZStack {
                CloveColors.background
                    .ignoresSafeArea()

                Group {
                    if analyticsRollout.state == .failed {
                        AnalyticsMigrationRecoveryView(rollout: analyticsRollout, databaseManager: container.databaseManager)
                    } else {
                        switch appState.phase {
                        case .loading:
                            Text("Loading...")
                        case .onboarding:
                            OnboardingView()
                                .environment(appState)
                        case .main:
                            MainTabView()
                                .environment(appState)
                        }
                    }
                }
                .devMenuReloadable()
                .accessibilityHidden(PopupManager.shared.currentPopup != nil)

                if (TutorialManager.shared.open) {
                    TutorialView()
                        .environment(TutorialManager.shared)
                }

                if let popup = PopupManager.shared.currentPopup {
                    PopupView(popup: popup)
                        .id(popup.id)
                }
            }
            .environment(\.dependencies, container)
            .foregroundStyle(CloveColors.primaryText)
            .toastable()
            .devMenuHost(appState: appState)
            .devClockBadge()
            .task {
                // SwiftUI owns @State storage. Resolving the launch phase after
                // the root view is installed prevents a fresh AppState value
                // from replacing a phase assigned during App initialization.
                guard appState.phase == .loading else { return }
                if analyticsRollout.state != .failed {
                    do {
                        let settings = onboardingCompleted
                            ? try container.settingsRepository.loadSettings() ?? .default
                            : .default
                        PopupManager.shared.checkAnnouncements(
                            settings: settings, isExistingUser: onboardingCompleted
                        )
                    } catch {
                        // Don't consume targeted notices using an unknown settings snapshot.
                        print("Unable to evaluate announcements: \(error)")
                    }
                }
                appState.phase = onboardingCompleted ? .main : .onboarding
            }
        }
    }
    
    init() {
        NotificationManager.shared.clearBadge()

        // Track app launch for review prompts and version updates
        AppReviewManager.shared.trackAppLaunch()

        if !selectedColor.isEmpty, let color = selectedColor.toColor() {
            Theme.shared.accent = color
        }
        _ = AnalyticsRolloutCoordinator.shared.prepareDatabase(container.databaseManager)

    }
}

private struct AnalyticsMigrationRecoveryView: View {
    let rollout: AnalyticsRolloutCoordinator
    let databaseManager: DatabaseManaging

    var body: some View {
        ContentUnavailableView {
            Label("Clove Needs to Finish Updating", systemImage: "arrow.triangle.2.circlepath")
        } description: {
            Text("Your health records have not been removed. Retry the local database update to continue.")
        } actions: {
            Button("Retry Update") { rollout.retry(databaseManager) }
                .buttonStyle(.borderedProminent)
                .tint(Theme.shared.accent)
        }
        .padding()
    }
}
