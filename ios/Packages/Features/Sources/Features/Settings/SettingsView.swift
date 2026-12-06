import SwiftUI
import Core
import DesignSystem

/// Profile, security and privacy settings, and sign out.
public struct SettingsView: View {
    @Environment(\.koshScreen) private var screen
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    @Bindable private var session: AppSession
    @State private var confirmingSignOut = false
    private let modeLabel: String

    /// - Parameter modeLabel: Where data comes from, e.g. "Demo (mock server)".
    public init(session: AppSession, modeLabel: String) {
        self.session = session
        self.modeLabel = modeLabel
    }

    public var body: some View {
        List {
            if let user = session.session {
                Section {
                    HStack(spacing: KoshSpacing.m) {
                        InitialsAvatar(name: user.name, size: screen.square(56))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.name).font(KoshFont.headline(screen))
                            Text("@\(user.handle)")
                                .font(KoshFont.subhead(screen))
                                .foregroundStyle(KoshColor.textSecondary)
                        }
                    }
                    .padding(.vertical, KoshSpacing.xxs)
                    .accessibilityElement(children: .combine)
                }
            }

            Section {
                Toggle(isOn: Binding(
                    get: { session.isLockEnabled },
                    set: { enabled in Task { await session.setLockEnabled(enabled) } }
                )) {
                    Label("Lock with Face ID", systemImage: "faceid")
                }
                Picker(selection: $session.lockAfter) {
                    ForEach(AppSession.LockAfter.allCases) { option in
                        Text(option.title).tag(option)
                    }
                } label: {
                    Label("Lock", systemImage: "timer")
                }
                .disabled(!session.isLockEnabled)
                LabeledContent {
                    Text("Trusted").foregroundStyle(KoshColor.success)
                } label: {
                    Label("This iPhone", systemImage: "checkmark.shield")
                }
            } header: {
                Text("Security")
            } footer: {
                Text("Kosh asks for Face ID when it opens and when you come back after this long. Turning the lock off needs Face ID too.")
            }

            Section {
                Toggle(isOn: $hideBalances) {
                    Label("Hide balances", systemImage: "eye.slash")
                }
            } header: {
                Text("Privacy")
            } footer: {
                Text("Shows ₹ •••••• instead of amounts. Kosh always covers the screen in the app switcher.")
            }

            Section("About") {
                LabeledContent("Mode", value: modeLabel)
                LabeledContent("Version", value: Self.version)
            }

            Section {
                Button("Sign out", role: .destructive) { confirmingSignOut = true }
                    .frame(maxWidth: .infinity)
            }
        }
        .tint(KoshColor.primary)
        .scrollContentBackground(.hidden)
        .background(KoshColor.background)
        .navigationTitle("Settings")
        .confirmationDialog("Sign out of Kosh?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { session.signOut() }
            Button("Stay signed in", role: .cancel) {}
        } message: {
            Text("You'll need to sign in again to use Kosh on this iPhone.")
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
