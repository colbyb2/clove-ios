import SwiftUI
import UIKit
import XCTest
@testable import Clove

/// Settings and Insights bind their NavigationStack to a typed route array. A pushed screen that
/// adds its own NavigationStack makes SwiftUI trap with `'try!' ... AnyNavigationPath.Error
/// .comparisonTypeMismatch` the next time that bound path changes (a tip's "Show me", a Settings
/// search result, or popping back). That was the 1.8.0 crash in
/// `NavigationColumnState.boundPathChange` / `NavigationAuthority.updateForRequest`.
///
/// A regression crashes the test process, which XCTest reports as a failure of this test.
@MainActor
final class NestedNavigationStackRegressionTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    func testTrackedSymptomsRouteSurvivesBoundPathChanges() {
        let router = SettingsRouter()
        host(BoundSettingsStack(router: router) {
            TrackedSymptomsSettingsView(loadSymptoms: {
                [TrackedSymptom(id: 1, name: "Headache"), TrackedSymptom(id: 2, name: "Nausea", isBinary: true)]
            })
        })

        router.path = [.tracking, .symptoms]
        spin()
        // A tip or search result opening another entry while Tracked Symptoms is showing.
        router.path = [.tracking, .customMetrics]
        spin()
        router.path = [.tracking, .symptoms]
        spin()
        // Back to the previous screen, then to the root.
        router.path.removeLast()
        spin()
        router.path = [.tracking, .symptoms]
        spin()
        router.path = []
        spin()

        XCTAssertEqual(router.path, [])
    }

    private func host<V: View>(_ view: V) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        self.window = window
        spin()
    }

    private func spin(_ seconds: TimeInterval = 0.8) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }
}

/// The same typed-path binding SettingsView uses, with the symptoms route under test.
private struct BoundSettingsStack<Symptoms: View>: View {
    @Bindable var router: SettingsRouter
    @ViewBuilder var symptoms: () -> Symptoms

    var body: some View {
        NavigationStack(path: $router.path) {
            Text("Settings")
                .navigationDestination(for: SettingsRoute.self) { route in
                    if route == .symptoms {
                        symptoms()
                    } else {
                        Text(SettingsDestinations.label(for: route))
                    }
                }
        }
    }
}
