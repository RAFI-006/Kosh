import Testing
import Foundation
@testable import Kosh

@MainActor
struct AppConfigTests {
    @Test func mockModeLaunchArgumentTurnsOnMockMode() {
        let config = AppConfig(arguments: ["Kosh", "-mockMode"], bundle: .main)
        #expect(config.isMockMode)
    }

    @Test func routerStartsOnHome() {
        let router = Router()
        #expect(router.selectedTab == .home)
        #expect(router.path.isEmpty)
    }
}
