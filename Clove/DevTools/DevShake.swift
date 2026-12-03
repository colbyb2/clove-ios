#if DEBUG
import SwiftUI
import UIKit

extension Notification.Name {
    /// Posted when the device is shaken (Simulator: Device ▸ Shake, or ⌃⌘Z).
    static let devMenuDeviceShake = Notification.Name("clove.devMenu.deviceShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .devMenuDeviceShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}

extension View {
    func onDevShake(perform action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: .devMenuDeviceShake)) { _ in
            action()
        }
    }
}
#endif
