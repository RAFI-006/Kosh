import SwiftUI
import DesignSystem

@main
struct KoshApp: App {
    @State private var container = AppContainer.live()

    var body: some Scene {
        WindowGroup {
            RootView(router: container.router)
                .environment(container)
                .koshResponsive()
        }
    }
}
