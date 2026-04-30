import SwiftUI

public struct RenoScannerRootView: View {
    @StateObject private var viewModel: LeadFlowViewModel

    public init(viewModel: LeadFlowViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    public var body: some View {
        NavigationStack {
            LandingView(viewModel: viewModel)
        }
    }
}
