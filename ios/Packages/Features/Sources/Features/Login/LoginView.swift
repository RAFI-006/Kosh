import SwiftUI
import Core
import DesignSystem

/// First screen when no one is signed in: username and password.
/// There's no sign-up; like a bank, Kosh already knows its customers.
public struct LoginView: View {
    @Environment(\.koshScreen) private var screen
    private let session: AppSession
    private let isDemo: Bool

    @State private var username = ""
    @State private var password = ""
    @FocusState private var focus: Field?

    private enum Field { case username, password }

    /// - Parameter isDemo: Running on the mock server; says so on screen.
    public init(session: AppSession, isDemo: Bool) {
        self.session = session
        self.isDemo = isDemo
    }

    private var canSubmit: Bool {
        !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty && !session.isSigningIn
    }

    public var body: some View {
        ZStack {
            KoshColor.brandGradient.ignoresSafeArea()
                .onTapGesture { focus = nil }

            VStack(spacing: screen.h(KoshSpacing.l)) {
                Spacer()
                KoshLogo()
                Text("Pay friends, ask for money back,\nand ask Kosh about your spending.")
                    .font(KoshFont.body(screen))
                    .foregroundStyle(KoshColor.onPrimary.opacity(0.9))
                    .multilineTextAlignment(.center)
                Spacer()

                VStack(spacing: screen.h(KoshSpacing.s)) {
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .username)
                        .onSubmit { focus = .password }
                        .modifier(LoginFieldStyle())
                        .accessibilityIdentifier("username")

                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focus, equals: .password)
                        .onSubmit(submit)
                        .modifier(LoginFieldStyle())
                        .accessibilityIdentifier("password")
                }
                .disabled(session.isSigningIn)

                if let message = session.message {
                    InfoBanner(.error, message: message)
                }
                OnGradientButton(
                    title: "Sign in",
                    systemImage: "person.crop.circle",
                    isLoading: session.isSigningIn,
                    action: submit
                )
                .disabled(!canSubmit)

                Label(
                    isDemo ? "Demo mode: sign in as rafi, password Kosh1234." : "Secured with Amazon Cognito and Face ID.",
                    systemImage: "lock.fill"
                )
                .font(KoshFont.caption(screen))
                .foregroundStyle(KoshColor.onPrimary.opacity(0.8))
                .multilineTextAlignment(.center)
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.l))
        }
    }

    private func submit() {
        guard canSubmit else { return }
        focus = nil
        Task {
            // A wrong password is cleared, so the next try starts fresh.
            if await !session.signIn(username: username, password: password) {
                password = ""
            }
        }
    }
}

/// A white, rounded field that reads well on the brand gradient.
private struct LoginFieldStyle: ViewModifier {
    @Environment(\.koshScreen) private var screen

    func body(content: Content) -> some View {
        content
            .font(KoshFont.body(screen))
            .foregroundStyle(KoshColor.textPrimary)
            .padding(.horizontal, KoshSpacing.m)
            .frame(minHeight: 52)
            .background(.white, in: RoundedRectangle(cornerRadius: KoshSpacing.buttonRadius, style: .continuous))
    }
}
