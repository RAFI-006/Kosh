import Foundation
import Observation
import Domain
import KoshData
import Core
import AI

/// Builds and holds the app's long-lived objects (API client, repositories,
/// security services). Views get it from the environment.
@MainActor
@Observable
final class AppContainer {
    let config: AppConfig
    let router: Router

    init(config: AppConfig, router: Router = Router()) {
        self.config = config
        self.router = router
    }

    static func live(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        bundle: Bundle = .main
    ) -> AppContainer {
        AppContainer(config: AppConfig(arguments: arguments, bundle: bundle))
    }
}

/// Settings read from launch arguments and Info.plist (filled from Config.xcconfig).
struct AppConfig: Sendable, Equatable {
    /// `-mockMode` launch argument: run against `MockServer` instead of AWS.
    let isMockMode: Bool
    let apiBaseURL: URL?
    let cognitoRegion: String
    let cognitoUserPoolID: String
    let cognitoClientID: String

    init(arguments: [String], bundle: Bundle) {
        func value(_ key: String) -> String {
            (bundle.object(forInfoDictionaryKey: key) as? String) ?? ""
        }
        let host = value("KoshAPIHost")
        isMockMode = arguments.contains("-mockMode") || host.isEmpty
        apiBaseURL = host.isEmpty ? nil : URL(string: "https://\(host)")
        cognitoRegion = value("KoshCognitoRegion")
        cognitoUserPoolID = value("KoshCognitoUserPoolID")
        cognitoClientID = value("KoshCognitoClientID")
    }
}
