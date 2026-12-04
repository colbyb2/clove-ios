import SwiftUI

struct AnnouncementPopupView: View {
    let popup: Popup
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.58).ignoresSafeArea()

                VStack(spacing: 0) {
                    HStack {
                        Text("A NOTE FROM CLOVE")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1.5)
                            .foregroundStyle(Theme.shared.accent)
                        Spacer()
                        Button(action: dismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(CloveColors.secondaryText)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(CloveColors.background))
                        }
                        .accessibilityLabel("Close announcement")
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 18)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Image(systemName: popup.icon ?? "megaphone.fill")
                                .font(.system(size: 32, weight: .medium))
                                .foregroundStyle(Theme.shared.accent)
                                .frame(width: 76, height: 76)
                                .background(
                                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                                        .fill(Theme.shared.accent.opacity(0.12))
                                )
                                .accessibilityHidden(true)

                            Text(popup.title)
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(CloveColors.primaryText)
                                .accessibilityAddTraits(.isHeader)

                            Text(popup.message)
                                .font(.body)
                                .foregroundStyle(CloveColors.secondaryText)
                                .lineSpacing(5)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(24)
                    }
                    .scrollBounceBehavior(.basedOnSize)

                    Button(action: dismiss) {
                        Text("Got it")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Theme.shared.accent, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
                .frame(maxWidth: 430)
                .frame(maxHeight: min(geometry.size.height - 32, 640))
                .background(CloveColors.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 28, y: 14)
                .padding(.horizontal, 20)
                .scaleEffect(isVisible || reduceMotion ? 1 : 0.96)
                .opacity(isVisible ? 1 : 0)
            }
        }
        .accessibilityAddTraits(.isModal)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                isVisible = true
            }
        }
    }

    private func dismiss() {
        PopupManager.shared.close()
    }
}

#Preview {
    AnnouncementPopupView(popup: AnnouncementContent.all[0].popup)
}
