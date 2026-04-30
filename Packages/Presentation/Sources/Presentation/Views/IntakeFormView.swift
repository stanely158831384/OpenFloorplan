import AppCore
import SwiftUI

public struct IntakeFormView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel
    @State private var isNavigatingToScan = false

    public init(viewModel: LeadFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("New Project")
                    .font(.system(size: 30, weight: .bold))
                    .padding(.top, 8)

                Text("Client Details — \(viewModel.selectedCategory.rawValue.capitalized)")
                    .font(.caption)
                    .foregroundStyle(PrototypeDesignSystem.textSecondary)
                    .textCase(.uppercase)

                VStack(spacing: 0) {
                    textField("👤 Full Name", text: $viewModel.clientName)
                    Divider()
                    textField("📞 Phone Number", text: $viewModel.clientPhone)
                    Divider()
                    textField("📍 Project Address", text: $viewModel.clientAddress)
                }
                .prototypeCard()

                Text("Budget Range")
                    .font(.caption)
                    .foregroundStyle(PrototypeDesignSystem.textSecondary)
                    .textCase(.uppercase)

                chipWrap(options: BudgetRange.allCases, selected: viewModel.budgetRange) { option in
                    viewModel.budgetRange = option
                } label: { $0.displayTitle }

                Text("Timeline")
                    .font(.caption)
                    .foregroundStyle(PrototypeDesignSystem.textSecondary)
                    .textCase(.uppercase)

                chipWrap(options: TimelinePreference.allCases, selected: viewModel.timeline) { option in
                    viewModel.timeline = option
                } label: { $0.displayTitle }

                Text(routeInfoText)
                    .font(.caption)
                    .foregroundStyle(PrototypeDesignSystem.brand)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PrototypeDesignSystem.brandLight)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                if !canContinueToScan {
                    Text("Please complete name, phone, and address before continuing.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button("Save Archive") {
                    guard canContinueToScan else { return }
                    viewModel.buildOrUpdateDraft()
                    Task {
                        await viewModel.saveDraftManually()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(PrototypeDesignSystem.brand)
                .frame(maxWidth: .infinity)
                .disabled(!canContinueToScan)

                if let message = viewModel.manualSaveStatusMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button("Continue to Scan") {
                    guard canContinueToScan else { return }
                    viewModel.buildOrUpdateDraft()
                    isNavigatingToScan = true
                }
                .buttonStyle(.borderedProminent)
                .tint(PrototypeDesignSystem.brand)
                .frame(maxWidth: .infinity)
                .disabled(!canContinueToScan)

                NavigationLink(isActive: $isNavigatingToScan) {
                    ScanningView(viewModel: viewModel)
                } label: {
                    EmptyView()
                }
                .hidden()
                .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(PrototypeDesignSystem.bg.ignoresSafeArea())
        .navigationTitle("")
        .inlineNavigationBarTitleDisplayModeIfSupported()
    }

    private func textField(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .padding(.horizontal, 6)
            .padding(.vertical, 14)
    }

    private var routeInfoText: String {
        switch viewModel.selectedCategory {
        case .landscaping:
            return "ℹ️ Outdoor scans use GPS-tagged video for property line verification."
        case .commercial, .residential:
            return "ℹ️ Route selected automatically by hardware capability."
        }
    }

    private var canContinueToScan: Bool {
        !viewModel.clientName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !viewModel.clientPhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !viewModel.clientAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func chipWrap<Option: Hashable>(
        options: [Option],
        selected: Option,
        onSelect: @escaping (Option) -> Void,
        label: @escaping (Option) -> String
    ) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    onSelect(option)
                } label: {
                    HStack(spacing: 6) {
                        Text(label(option))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if option == selected {
                            Image(systemName: "checkmark")
                                .foregroundStyle(PrototypeDesignSystem.brand)
                                .font(.caption.weight(.bold))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .padding(.horizontal, 12)
                    .background(option == selected ? PrototypeDesignSystem.brandLight : PrototypeDesignSystem.field)
                    .clipShape(Capsule())
                    .overlay {
                        Capsule()
                            .stroke(option == selected ? PrototypeDesignSystem.brand : Color.gray.opacity(0.25), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private extension BudgetRange {
    var displayTitle: String {
        switch self {
        case .under50k: return "Under $50K"
        case .from50kTo100k: return "$50K–$100K"
        case .from100kTo250k: return "$100K–$250K"
        case .above250k: return "Over $250K"
        }
    }
}

private extension TimelinePreference {
    var displayTitle: String {
        switch self {
        case .asap: return "ASAP"
        case .oneToThreeMonths: return "1–3 Months"
        case .threeToSixMonths: return "3–6 Months"
        case .flexible: return "Flexible"
        }
    }
}
