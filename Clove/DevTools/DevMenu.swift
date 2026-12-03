import SwiftUI

// MARK: - Dev Menu entry point
//
// Everything under Clove/DevTools is compiled only in DEBUG builds. The single
// exception is `View.devMenuHost(appState:)` below, which is a no-op in Release
// so `CloveApp` can call it unconditionally.

extension View {
    /// Installs the developer menu (shake to open, app reload support) on the app root.
    /// Does nothing in Release builds.
    @ViewBuilder
    func devMenuHost(appState: AppState) -> some View {
#if DEBUG
        modifier(DevMenuHostModifier(appState: appState))
#else
        self
#endif
    }

    /// Lets the dev menu rebuild the main UI after it rewrites data, so every
    /// screen reloads from the database. Does nothing in Release builds.
    @ViewBuilder
    func devMenuReloadable() -> some View {
#if DEBUG
        modifier(DevMenuReloadModifier())
#else
        self
#endif
    }
}

#if DEBUG

/// Shared state for the developer menu. Main-actor only.
@MainActor
@Observable
final class DevMenu {
    static let shared = DevMenu()

    /// Whether the dev menu sheet is showing.
    var isPresented = false

    /// Changing this rebuilds the app's main view tree (see `devMenuReloadable`).
    private(set) var reloadToken = UUID()

    /// Label for the blocking progress overlay while a long action runs. `nil` when idle.
    private(set) var busyLabel: String?

    /// Transient result banner shown at the top of the dev menu.
    var banner: DevBanner?

    /// The app's launch state, so tools can send the user back to onboarding.
    /// Set by `DevMenuHostModifier`.
    weak var appState: AppState?

    private init() {}

    func present() { isPresented = true }
    func dismiss() { isPresented = false }

    /// Rebuilds the main UI so every screen reloads from the database.
    func reloadApp() {
        reloadToken = UUID()
    }

    func notify(_ message: String, style: DevBanner.Style = .success) {
        banner = DevBanner(message: message, style: style)
    }

    /// Runs a dev action with a progress overlay, reports the result as a banner,
    /// and optionally reloads the app afterwards.
    ///
    /// - Parameters:
    ///   - label: Shown in the progress overlay, e.g. "Generating 180 days…".
    ///   - reloadsApp: Pass `true` for anything that changes the database or app-wide state.
    ///   - work: Returns the success message for the banner. Throwing shows an error banner.
    func run(_ label: String, reloadsApp: Bool = true, work: @escaping @MainActor () throws -> String) {
        guard busyLabel == nil else { return }
        busyLabel = label
        Task { @MainActor in
            // Let the overlay render before synchronous work blocks the main thread.
            try? await Task.sleep(for: .milliseconds(60))
            do {
                let message = try work()
                if reloadsApp { reloadApp() }
                notify(message, style: .success)
            } catch {
                notify("\(label.trimmingCharacters(in: CharacterSet(charactersIn: "…."))) failed: \(error.localizedDescription)", style: .failure)
            }
            busyLabel = nil
        }
    }
}

struct DevBanner: Identifiable, Equatable {
    enum Style { case success, failure, info }
    let id = UUID()
    let message: String
    let style: Style
}

// MARK: - Host modifiers

private struct DevMenuHostModifier: ViewModifier {
    let appState: AppState
    @State private var devMenu = DevMenu.shared

    func body(content: Content) -> some View {
        content
            .onAppear { devMenu.appState = appState }
            .onDevShake { devMenu.present() }
            .sheet(isPresented: $devMenu.isPresented) {
                DevMenuView()
                    .environment(appState)
                    .environment(devMenu)
            }
    }
}

private struct DevMenuReloadModifier: ViewModifier {
    @State private var devMenu = DevMenu.shared

    func body(content: Content) -> some View {
        content.id(devMenu.reloadToken)
    }
}

#endif
