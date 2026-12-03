import SwiftUI

// MARK: - Clock badge
//
// A small "Pretend" capsule at the top of the app while `AppClock` is shifted. The
// extension is available in every configuration so `CloveApp` can call it unconditionally,
// but it does nothing in Release builds.

extension View {
    /// Shows a top-center badge while the developer clock is pretending it is another day.
    /// Does nothing in Release builds.
    @ViewBuilder
    func devClockBadge() -> some View {
#if DEBUG
        modifier(DevClockBadgeModifier())
#else
        self
#endif
    }
}

#if DEBUG

private struct DevClockBadgeModifier: ViewModifier {
    /// Reading the same key `AppClock` writes keeps the badge in sync with every change.
    @AppStorage(AppClock.overrideKey) private var dayOffset = 0

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if dayOffset != 0 {
                DevClockBadge(date: AppClock.now)
                    .padding(.top, 4)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct DevClockBadge: View {
    let date: Date

    var body: some View {
        Label {
            Text("Pretend: \(date.formatted(.dateTime.month(.abbreviated).day()))")
        } icon: {
            Image(systemName: "clock.arrow.2.circlepath")
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.orange.gradient))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Developer clock is pretending today is \(date.formatted(.dateTime.month(.wide).day()))")
    }
}

#endif
