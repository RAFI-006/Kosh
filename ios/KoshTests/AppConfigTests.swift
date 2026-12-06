import Testing
import Foundation
import Domain
import Core
import AI
@testable import Kosh

@MainActor
struct AppConfigTests {
    @Test func mockModeLaunchArgumentTurnsOnMockMode() {
        let config = AppConfig(arguments: ["Kosh", "-mockMode"], bundle: .main)
        #expect(config.isMockMode)
        #expect(!config.isUITesting)
        #expect(config.mockLatency == .milliseconds(300))
    }

    @Test func uiTestingRemovesMockLatency() {
        let config = AppConfig(arguments: ["Kosh", "-mockMode", "-uiTesting"], bundle: .main)
        #expect(config.isUITesting)
        #expect(config.mockLatency == .zero)
    }

    @Test func faceIDIsOnlySkippedUnderUITesting() {
        let uiTest = AppContainer(config: AppConfig(arguments: ["Kosh", "-mockMode", "-uiTesting"], bundle: .main))
        let normal = AppContainer(config: AppConfig(arguments: ["Kosh", "-mockMode"], bundle: .main))
        #expect(uiTest.authenticator is ApprovingAuthenticator)
        #expect(normal.authenticator is BiometricAuthenticator)
    }
}

@MainActor
struct AppContainerTests {
    private func mockContainer() -> AppContainer {
        AppContainer(config: AppConfig(arguments: ["Kosh", "-mockMode", "-uiTesting"], bundle: .main))
    }

    @Test func mockModeServesRafisAccounts() async throws {
        let accounts = try await mockContainer().getAccounts.execute()
        #expect(accounts.map(\.name) == ["Savings", "Current"])
    }

    @Test func mockModeMovesMoneyEndToEnd() async throws {
        let container = mockContainer()
        let amit = try #require(try await container.findPerson.execute(query: "@amit").first)
        let draft = try TransferDraft(fromAccountID: "a1", payee: amit, amount: Money(paise: 50_000), note: "Dinner")

        let sent = try await container.sendMoney.execute(draft)

        #expect(try await container.getTransactions.execute().transactions.first?.id == sent.id)
        let savings = try #require(try await container.getAccounts.execute().first)
        #expect(savings.balance == Money(paise: 12_500_000))
    }
}

@MainActor
struct RouterTests {
    @Test func startsOnHome() {
        let router = Router()
        #expect(router.selectedTab == .home)
        #expect(router.path.isEmpty)
    }

    @Test func assistantOpensScreensFromAnyTab() {
        let router = Router()
        router.selectedTab = .assistant
        router.open(.requests)
        #expect(router.selectedTab == .home)
        #expect(router.path.count == 1)

        router.open(.settings)
        #expect(router.selectedTab == .settings)
    }

    @Test func pushAndPop() {
        let router = Router()
        router.push(.transactions)
        router.push(.person(Person(id: "p2", name: "Amit Shah", handle: "amit")))
        #expect(router.path.count == 2)

        router.pop()
        #expect(router.path.count == 1)

        router.pop()
        router.pop()
        #expect(router.path.isEmpty)
    }

    @Test func showTabClearsStack() {
        let router = Router()
        router.push(.requests)
        router.show(.pay)
        #expect(router.selectedTab == .pay)
        #expect(router.path.isEmpty)
    }

    @Test func payingSomeoneStartsAFreshFlowForThem() {
        let router = Router()
        let amit = Person(id: "p2", name: "Amit Shah", handle: "amit")
        let firstFlow = router.payFlowID

        router.startPayment(to: amit)

        #expect(router.selectedTab == .pay)
        #expect(router.payPreset == amit)
        #expect(router.payFlowID != firstFlow)
    }

    @Test func sendButtonClearsAnEarlierPreset() {
        let router = Router()
        router.startPayment(to: Person(id: "p2", name: "Amit Shah", handle: "amit"))
        let presetFlow = router.payFlowID

        router.handle(.pay)

        #expect(router.payPreset == nil)
        #expect(router.payFlowID != presetFlow)
    }
}
