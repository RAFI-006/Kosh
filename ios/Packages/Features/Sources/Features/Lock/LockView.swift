import SwiftUI
import Core
import DesignSystem

/// Shown over the app on launch and when you come back after the timeout.
/// Asks for Face ID straight away; the button is there if you cancel.
public struct LockView: View {
    @Environment(\.koshScreen) private var screen
    private let session: AppSession

    public init(session: AppSession) {
        self.session = session
    }

    public var body: some View {
        ZStack {
            KoshColor.brandGradient.ignoresSafeArea()

            VStack(spacing: screen.h(KoshSpacing.l)) {
                Spacer()
                KoshLogo(showsName: false)
                VStack(spacing: KoshSpacing.xs) {
                    Text("Welcome back\(session.session.map { ", \($0.firstName)" } ?? "")")
                        .font(KoshFont.title(screen))
                        .foregroundStyle(KoshColor.onPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Label("Kosh is locked", systemImage: "lock.fill")
                        .font(KoshFont.subhead(screen))
                        .foregroundStyle(KoshColor.onPrimary.opacity(0.8))
                }
                Spacer()

                if let message = session.message {
                    InfoBanner(.error, message: message)
                }
                OnGradientButton(title: "Unlock with Face ID", systemImage: "faceid", isLoading: session.isUnlocking) {
                    Task { await session.unlock() }
                }
                Text("Your device passcode works too.")
                    .font(KoshFont.caption(screen))
                    .foregroundStyle(KoshColor.onPrimary.opacity(0.8))
                Button("Not \(session.session?.firstName ?? "you")? Sign out") { session.signOut() }
                    .font(KoshFont.subhead(screen).weight(.semibold))
                    .foregroundStyle(KoshColor.onPrimary)
                    .frame(minHeight: KoshSpacing.minTapTarget)
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.l))
        }
        .task { await session.unlock() }
    }
}
