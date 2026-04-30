import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

public struct AISettingsView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel
    @Environment(\.openURL) private var openURL

    public init(viewModel: LeadFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Form {
            Section("Scope Engine") {
                Picker("Model", selection: $viewModel.selectedAIProvider) {
                    ForEach(LeadFlowViewModel.AIScopeProvider.allCases) { provider in
                        Text(provider.title).tag(provider)
                    }
                }
                .onChange(of: viewModel.selectedAIProvider) { _, newValue in
                    viewModel.applyAIProvider(newValue)
                }
            }

            Section("Model Status") {
                Text(viewModel.aiModelAvailabilityDescription)
                    .font(.subheadline)

                if let status = viewModel.aiSettingsStatusMessage {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Agent Tuning") {
                Stepper(
                    "Max Follow-up Questions: \(viewModel.scopeAgentSettings.maxFollowUpQuestions)",
                    value: $viewModel.scopeAgentSettings.maxFollowUpQuestions,
                    in: 3 ... 12
                )

                Toggle("Require Location Field", isOn: $viewModel.scopeAgentSettings.requireLocation)
                Toggle("Require Work Type Field", isOn: $viewModel.scopeAgentSettings.requireWorkType)
                Toggle("Require Material Field", isOn: $viewModel.scopeAgentSettings.requireMaterial)
                Toggle("Ask Occupation Question", isOn: $viewModel.scopeAgentSettings.includeOccupationQuestion)
                Toggle("Ask Budget Question", isOn: $viewModel.scopeAgentSettings.includeBudgetQuestion)
                Toggle("Ask Designer Question", isOn: $viewModel.scopeAgentSettings.includeDesignerQuestion)
            }

            Section("Actions") {
                Button("Check Availability") {
                    viewModel.refreshAIModelAvailability()
                }

                Button(viewModel.isInstallingAIModel ? "Installing..." : "Install / Prepare") {
                    Task {
                        await viewModel.installSelectedAIProvider()
                    }
                }
                .disabled(viewModel.isInstallingAIModel)

                if viewModel.shouldRecommendRulesEngine {
                    Button("Use Rules Engine (Recommended)") {
                        viewModel.switchToRulesEngineForCompatibility()
                    }
                }

                #if canImport(UIKit)
                Button("Open iOS Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    openURL(url)
                }
                #endif
            }
        }
        .navigationTitle("AI Settings")
        .onAppear {
            viewModel.refreshAIModelAvailability()
        }
    }
}
