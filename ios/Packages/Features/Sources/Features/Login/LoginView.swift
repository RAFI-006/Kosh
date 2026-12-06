import SwiftUI
import Core
import DesignSystem

/// First screen when no one is signed in.
public struct LoginView: View {
    @Environment(\.koshScreen) private var screen
    private let session: AppSession
    private let isDemo: Bool

    /// - Parameter isDemo: Running on the mock server; says so on screen.
    public init(session: AppSession, isDemo: Bool) {
        self.session = session
        self.isDemo = isDemo
    }

    public var body: some View {
        ZStack {
            KoshColor.brandGradient.ignoresSafeArea()

            VStack(spacing: screen.h(KoshSpacing.l)) {
                Spacer()
                KoshLogo()
                Text("Pay friends, ask for money back,\nand ask Kosh about your spending.")
                    .font(KoshFont.body(screen))
                    .foregroundStyle(KoshColor.onPrimary.opacity(0.9))
                    .multilineTextAlignment(.center)
                Spacer()

                if let message = session.message {
                    InfoBanner(.error, message: message)
                }
                OnGradientButton(
                    title: isDemo ? "Sign in as Rafi (demo)" : "Sign in",
                    systemImage: "person.crop.circle",
                    isLoading: session.isSigningIn
                ) {
                    Task { await session.signIn() }
                }
                Label(
                    isDemo ? "Demo mode: no real money moves." : "Secured with OAuth 2.0 and Face ID.",
                    systemImage: "lock.fill"
                )
                .font(KoshFont.caption(screen))
                .foregroundStyle(KoshColor.onPrimary.opacity(0.8))
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.l))
        }
    }
}
