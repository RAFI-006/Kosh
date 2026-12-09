import SwiftUI
import Observation
import Domain
import Features
import Core
import AI

/// App-wide navigation state.
@MainActor
@Observable
final class Router {
    enum Tab: Hashable {
        case home, pay, assistant, insights, settings
    }

    /// Screens pushed onto the Home stack.
    enum Destination: Hashable {
        case transactions
        /// Carries the whole `Person` so the header shows before activity loads.
        case person(Person)
        case requests
        case qr
    }

    var selectedTab: Tab = .home
    var path = NavigationPath()

    /// Who the Pay tab starts with, and an id that changes each time a
    /// payment is started from elsewhere, so the Pay flow is rebuilt fresh.
    private(set) var payPreset: Person?
    private(set) var payFlowID = UUID()

    func push(_ destination: Destination) { path.append(destination) }

    func pop() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    func popToRoot() { path = NavigationPath() }

    /// Switches tab and clears the Home stack, e.g. after a payment's receipt.
    func show(_ tab: Tab) {
        popToRoot()
        selectedTab = tab
    }

    /// Back to a fresh Home, e.g. after signing out.
    func reset() {
        path = NavigationPath()
        selectedTab = .home
        payPreset = nil
        payFlowID = UUID()
    }

    /// Opens Pay on the amount step for `person`, e.g. from their page.
    func startPayment(to person: Person) {
        payPreset = person
        payFlowID = UUID()
        selectedTab = .pay
    }

    /// Where an assistant's "Open …" button leads.
    func open(_ screen: AppScreen) {
        switch screen {
        case .transactions: show(.home); push(.transactions)
        case .requests: show(.home); push(.requests)
        case .qr: show(.home); push(.qr)
        case .insights: selectedTab = .insights
        case .settings: selectedTab = .settings
        }
    }

    /// Where a tap on Home leads.
    func handle(_ route: HomeRoute) {
        switch route {
        case .transactions: push(.transactions)
        case .person(let person): push(.person(person))
        case .request: push(.requests)
        case .scanQR: push(.qr)
        case .pay:
            // The plain Send button starts a new, empty payment.
            if payPreset != nil {
                payPreset = nil
                payFlowID = UUID()
            }
            selectedTab = .pay
        case .assistant: selectedTab = .assistant
        }
    }
}

struct RootView: View {
    @Bindable var router: Router
    @Environment(AppContainer.self) private var container
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let session = container.session

        Group {
            if session.phase == .signedOut {
                LoginView(session: session, isDemo: container.config.isMockMode)
            } else {
                // The lock sits on top, so unlocking returns you to where you were.
                tabs
                    .accessibilityHidden(session.phase == .locked)
                    .overlay {
                        if session.phase == .locked {
                            LockView(session: session)
                                .transition(.opacity)
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.phase)
        // Covers balances in the app switcher.
        .overlay {
            if scenePhase != .active && session.phase == .unlocked {
                PrivacyCover()
            }
        }
        // Above everything, including sign-in: the user decides before using Kosh.
        .overlay {
            if container.showsDebugWarning {
                DebugWarningView { container.showsDebugWarning = false }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: container.showsDebugWarning)
        .onChange(of: scenePhase) { old, new in
            if new == .background { session.didEnterBackground() }
            if new == .active && old == .background { session.willEnterForeground() }
        }
        .onChange(of: session.phase) { _, phase in
            if phase == .signedOut { router.reset() }
        }
    }

    private var tabs: some View {
        TabView(selection: $router.selectedTab) {
            NavigationStack(path: $router.path) {
                HomeView(
                    getAccounts: container.getAccounts,
                    getTransactions: container.getTransactions,
                    firstName: container.session.session?.firstName,
                    onNavigate: router.handle
                )
                .navigationDestination(for: Router.Destination.self, destination: destinationView)
            }
            .tabItem { Label("Home", systemImage: "house") }
            .tag(Router.Tab.home)

            // PayView has its own NavigationStack for the flow's steps.
            PayView(
                findPerson: container.findPerson,
                getPayees: container.getPayees,
                addPayee: container.addPayee,
                getAccounts: container.getAccounts,
                sendMoney: container.sendMoney,
                authenticator: container.authenticator,
                payee: router.payPreset,
                onFinish: { router.show(.home) }
            )
            .id(router.payFlowID)
            .tabItem { Label("Pay", systemImage: "indianrupeesign.circle") }
            .tag(Router.Tab.pay)

            NavigationStack {
                AssistantView(
                    model: container.model,
                    tools: container.assistantTools,
                    sendMoney: container.sendMoney,
                    requestMoney: container.requestMoney,
                    authenticator: container.authenticator,
                    onOpenScreen: router.open
                )
            }
                .tabItem { Label("Assistant", systemImage: "sparkles") }
                .tag(Router.Tab.assistant)

            NavigationStack {
                InsightsView(tools: container.assistantTools) { router.selectedTab = .assistant }
            }
                .tabItem { Label("Insights", systemImage: "chart.pie") }
                .tag(Router.Tab.insights)

            NavigationStack {
                SettingsView(session: container.session, modeLabel: container.modeLabel)
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(Router.Tab.settings)
        }
    }

    @ViewBuilder
    private func destinationView(_ destination: Router.Destination) -> some View {
        switch destination {
        case .transactions:
            TransactionsView(getTransactions: container.getTransactions) { person in
                router.push(.person(person))
            }
        case .person(let person):
            PersonView(
                person: person,
                getActivity: container.getPersonActivity,
                services: container.requestServices,
                onPay: router.startPayment
            )
        case .requests:
            RequestsView(services: container.requestServices) { person in
                router.push(.person(person))
            }
        case .qr:
            QRView(me: container.session.session, findPerson: container.findPerson, onPay: router.startPayment)
        }
    }
}
