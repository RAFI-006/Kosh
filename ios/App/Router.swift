import SwiftUI
import Observation
import Domain
import Features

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
    var isLocked = false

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

    /// Where a tap on Home leads.
    func handle(_ route: HomeRoute) {
        switch route {
        case .transactions: push(.transactions)
        case .person(let person): push(.person(person))
        case .request: push(.requests)
        case .scanQR: push(.qr)
        case .pay: selectedTab = .pay
        case .assistant: selectedTab = .assistant
        }
    }
}

struct RootView: View {
    @Bindable var router: Router
    @Environment(AppContainer.self) private var container

    var body: some View {
        if router.isLocked {
            LockView()
        } else {
            TabView(selection: $router.selectedTab) {
                NavigationStack(path: $router.path) {
                    HomeView(
                        getAccounts: container.getAccounts,
                        getTransactions: container.getTransactions,
                        onNavigate: router.handle
                    )
                    .navigationDestination(for: Router.Destination.self, destination: destinationView)
                }
                .tabItem { Label("Home", systemImage: "house") }
                .tag(Router.Tab.home)

                // PayView has its own NavigationStack for the flow's steps.
                PayView(
                    findPerson: container.findPerson,
                    getAccounts: container.getAccounts,
                    getTransactions: container.getTransactions,
                    sendMoney: container.sendMoney,
                    authenticator: container.authenticator,
                    onFinish: { router.show(.home) }
                )
                .tabItem { Label("Pay", systemImage: "indianrupeesign.circle") }
                .tag(Router.Tab.pay)

                NavigationStack { AssistantView() }
                    .tabItem { Label("Assistant", systemImage: "sparkles") }
                    .tag(Router.Tab.assistant)

                NavigationStack { InsightsView() }
                    .tabItem { Label("Insights", systemImage: "chart.pie") }
                    .tag(Router.Tab.insights)

                NavigationStack { SettingsView() }
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(Router.Tab.settings)
            }
        }
    }

    @ViewBuilder
    private func destinationView(_ destination: Router.Destination) -> some View {
        switch destination {
        case .transactions:
            TransactionsView(getTransactions: container.getTransactions) { person in
                router.push(.person(person))
            }
        case .person: PersonView()
        case .requests: RequestsView()
        case .qr: QRView()
        }
    }
}
