import Foundation
import LocalAuthentication

public enum AuthenticationResult: Equatable, Sendable {
    case approved
    /// The user backed out. Not an error: show nothing.
    case cancelled
    /// `message` is safe to show and says what to do next.
    case failed(message: String)
}

/// Asks the person holding the phone to prove it's them before something
/// sensitive, such as sending money.
public protocol UserAuthenticator: Sendable {
    func authenticate(reason: String) async -> AuthenticationResult
}

/// Face ID (or Touch ID), falling back to the device passcode.
///
/// In the Simulator, turn on Features → Face ID → Enrolled, then pick
/// "Matching Face" when the prompt shows.
public struct BiometricAuthenticator: UserAuthenticator {
    public init() {}

    public func authenticate(reason: String) async -> AuthenticationResult {
        // A fresh context each time, so an earlier success is never reused.
        let context = LAContext()
        var setupError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &setupError) else {
            return .failed(message: "Set up Face ID or a passcode in the Settings app to approve payments.")
        }
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return .approved
        } catch let error as LAError where [.userCancel, .appCancel, .systemCancel].contains(error.code) {
            return .cancelled
        } catch {
            return .failed(message: "We couldn't confirm it's you. Try again.")
        }
    }
}

/// Approves without asking. Only for UI tests (`-uiTesting`) and previews,
/// where there's no face to scan.
public struct ApprovingAuthenticator: UserAuthenticator {
    public init() {}

    public func authenticate(reason: String) async -> AuthenticationResult { .approved }
}
