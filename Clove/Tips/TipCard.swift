import SwiftUI

struct TipCard: View {
    let tip: Tip
    let first: Bool
    let show: () -> Void
    let notNow: () -> Void
    let retire: () -> Void
    let turnOff: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Tip", systemImage: tip.icon).font(.caption.weight(.semibold))
                Spacer()
                Menu {
                    Button("Don't show this tip", action: retire)
                    Button("Turn off tips", action: turnOff)
                } label: { Image(systemName: "ellipsis").padding(8) }
                Button(action: notNow) { Image(systemName: "xmark").padding(8) }
                    .accessibilityLabel("Not now")
            }
            Text(tip.body).fixedSize(horizontal: false, vertical: true)
            if first { Text("You can turn tips off anytime.").font(.caption).foregroundStyle(CloveColors.secondaryText) }
            Button(action: show) { Label("Show me", systemImage: "chevron.right").labelStyle(.titleAndIcon) }
                .foregroundStyle(Theme.shared.accent)
        }
        .padding(CloveSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CloveColors.card, in: RoundedRectangle(cornerRadius: CloveCorners.medium))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tip. \(tip.body)\(first ? " You can turn tips off anytime." : "")")
        .accessibilityAction(named: "Show me", show)
        .accessibilityAction(named: "Not now", notNow)
        .accessibilityAction(named: "Don't show this tip", retire)
        .accessibilityAction(named: "Turn off tips", turnOff)
    }
}
