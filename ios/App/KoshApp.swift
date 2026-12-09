import SwiftUI
import DesignSystem
import Core

@main
struct KoshApp: App {
    @State private var container = AppContainer.live()

    var body: some Scene {
        WindowGroup {
            RootView(router: container.router)
                .environment(container)
                .koshResponsive()
                // Screenshots and recordings show a black window. Off for UI tests,
                // which attach screenshots when they fail.
                .screenshotProtected(!container.config.isUITesting)
        }
    }
}
