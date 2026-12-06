import SwiftUI
import DesignSystem

/// The Kosh mark: a rupee in a soft white tile, with the name under it.
struct KoshLogo: View {
    @Environment(\.koshScreen) private var screen
    var showsName = true

    var body: some View {
        VStack(spacing: KoshSpacing.s) {
            Image(systemName: "indianrupeesign")
                .font(.system(size: screen.square(36), weight: .bold))
                .foregroundStyle(KoshColor.onPrimary)
                .frame(width: screen.square(72), height: screen.square(72))
                .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.3)))
            if showsName {
                Text("Kosh")
                    .font(.system(size: screen.font(34), weight: .bold))
                    .foregroundStyle(KoshColor.onPrimary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kosh")
    }
}

/// White, full-width button for screens on the brand gradient, where the
/// gradient `PrimaryButton` wouldn't show.
struct OnGradientButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var systemImage: String?
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView().tint(KoshColor.primary)
                } else {
                    Label {
                        Text(title)
                    } icon: {
                        if let systemImage { Image(systemName: systemImage) }
                    }
                }
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(KoshColor.deepIndigo)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(.white, in: RoundedRectangle(cornerRadius: KoshSpacing.buttonRadius, style: .continuous))
            .opacity(isEnabled ? 1 : 0.6)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isLoading)
        .accessibilityLabel(title)
    }
}

/// Covers the app in the app switcher, so balances never show there.
public struct PrivacyCover: View {
    public init() {}

    public var body: some View {
        ZStack {
            KoshColor.brandGradient.ignoresSafeArea()
            KoshLogo()
        }
        .accessibilityHidden(true)
    }
}
