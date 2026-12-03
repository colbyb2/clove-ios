#if DEBUG
import SwiftUI

// STUB — implemented by the "Data Lab UI & presets" work stream.

/// A one-tap environment setup shown as a chip on the dev menu home screen.
struct DevPreset: Identifiable {
    enum Kind {
        /// Generate this scenario (respecting its writeMode).
        case scenario(DevScenario)
        /// Wipe everything and return to onboarding, like a brand-new install.
        case freshInstall
    }

    let id: String
    let title: String
    let icon: String
    let tint: Color
    /// One sentence shown in the confirmation dialog.
    let detail: String
    let kind: Kind
}

enum DevPresets {
    static let all: [DevPreset] = []

    /// Runs the preset through `DevMenu.shared.run` (progress overlay, banner, app reload).
    @MainActor
    static func apply(_ preset: DevPreset) {}
}
#endif
