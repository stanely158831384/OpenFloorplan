import SwiftUI
import Presentation

@main
struct RenoScannerProApp: App {
    var body: some Scene {
        WindowGroup {
            RenoScannerRootView(viewModel: AppBootstrap.makeLeadFlowViewModel())
        }
    }
}
