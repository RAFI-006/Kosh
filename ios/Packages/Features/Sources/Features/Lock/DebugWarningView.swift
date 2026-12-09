import SwiftUI
import DesignSystem

/// Shown at launch when `SecurityMonitor` finds a debugger attached.
/// The user can carry on at their own risk, or close Kosh and turn
/// Developer Mode off first. iOS doesn't let an app change that setting
/// or open its page, so we explain where it is.
public struct DebugWarningView: View {
    @Environment(\.koshScreen) private var screen
    private let onContinue: () -> Void

    public init(onContinue: @escaping () -> Void) {
        self.onContinue = onContinue
    }

    public var body: some View {
        ZStack {
            KoshColor.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: screen.h(KoshSpacing.l)) {
                    Image(systemName: "ladybug.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(KoshColor.warning)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: KoshSpacing.s) {
                        Text("This device is in debug mode")
                            .font(KoshFont.title(screen))
                            .foregroundStyle(KoshColor.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Text("A debugger is attached to Kosh. While it is, another app or computer could read what's on screen and in memory, including your balances and sign-in details.")
                            .font(KoshFont.body(screen))
                            .foregroundStyle(KoshColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: KoshSpacing.s) {
                        Text("To turn it off")
                            .font(KoshFont.headline(screen))
                            .foregroundStyle(KoshColor.textPrimary)
                        step(1, "Close Kosh and disconnect from Xcode or any debugging tool.")
                        step(2, "Open Settings › Privacy & Security › Developer Mode.")
                        step(3, "Turn Developer Mode off and restart your iPhone.")
                    }

                    InfoBanner(.warning, message: "If you continue, use Kosh only on a device and computer you trust.")
                }
                .koshContentColumn()
                .padding(.vertical, screen.h(KoshSpacing.l))
            }

        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: KoshSpacing.s) {
                PrimaryButton("Continue anyway", action: onContinue)
                    .accessibilityIdentifier("debugWarning.continue")
                Text("Swipe up to close Kosh if you'd rather turn it off first.")
                    .font(KoshFont.caption(screen))
                    .foregroundStyle(KoshColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .koshContentColumn()
            .padding(.vertical, KoshSpacing.m)
            .background(KoshColor.background)
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: KoshSpacing.s) {
            Text("\(number).")
                .font(KoshFont.subhead(screen).weight(.semibold))
                .foregroundStyle(KoshColor.primary)
            Text(text)
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    DebugWarningView {}
        .koshResponsive()
}
