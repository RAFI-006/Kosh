import SwiftUI
import Observation
import Features

/// App-wide navigation state.
@MainActor
@Observable
final class Router {
    enum Tab: Hashable {
        case home, pay, assistant, insights, settings
    }

    enum Destination: Hashable {
        case person(id: String)
        case requests
        case qr
    }

    var selectedTab: Tab = .home
    var path = NavigationPath()
    var isLocked = false

    func push(_ destination: Destination) { path.append(destination) }
    func popToRoot() { path = NavigationPath() }
}

struct RootView: View {
    @Bindable var router: Router

    var body: some View {
        if router.isLocked {
            LockView()
        } else {
            TabView(selection: $router.selectedTab) {
                NavigationStack(path: $router.path) {
                    HomeView()
                        .navigationDestination(for: Router.Destination.self, destination: destinationView)
                }
                .tabItem { Label("Home", systemImage: "house") }
                .tag(Router.Tab.home)

                NavigationStack { PayView() }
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
        case .person: PersonView()
        case .requests: RequestsView()
        case .qr: QRView()
        }
    }
}
