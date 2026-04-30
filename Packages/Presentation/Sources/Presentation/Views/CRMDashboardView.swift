import AppCore
import SwiftUI

public struct CRMDashboardView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel

    public init(viewModel: LeadFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        List {
            Section("Filters") {
                TextField("Search name / phone / address", text: $viewModel.crmSearchText)

                Picker("Stage", selection: $viewModel.crmStageFilter) {
                    ForEach(LeadFlowViewModel.CRMStageFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.menu)
            }

            Section("Clients (\(viewModel.crmVisibleLeads.count))") {
                if viewModel.crmVisibleLeads.isEmpty {
                    Text("No matching clients.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.crmVisibleLeads) { lead in
                        NavigationLink {
                            CRMLeadDetailView(viewModel: viewModel, leadID: lead.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(lead.client.name.isEmpty ? "Unnamed Client" : lead.client.name)
                                        .font(.headline)
                                    Spacer()
                                    Text(lead.crmStage.title)
                                        .font(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(stageColor(for: lead.crmStage).opacity(0.18))
                                        .foregroundStyle(stageColor(for: lead.crmStage))
                                        .clipShape(Capsule())
                                }

                                Text("\(lead.context.category.rawValue.capitalized) • \(lead.client.phone)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)

                                if let scan = lead.scanResult {
                                    Text("Scan: \(scan.source.rawValue) • \(Int(scan.squareFeet)) sq ft")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("Scan: Not captured yet")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete(perform: deleteRows)
                }
            }

            if let message = viewModel.crmStatusMessage {
                Section("Status") {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Client CRM")
        .refreshable {
            await viewModel.refreshCRMLeads()
        }
        .task {
            await viewModel.refreshCRMLeads()
        }
        .toolbar {
            ToolbarItem {
                Button("Refresh") {
                    Task {
                        await viewModel.refreshCRMLeads()
                    }
                }
            }
        }
    }

    private func deleteRows(at offsets: IndexSet) {
        let visible = viewModel.crmVisibleLeads
        var ids: [UUID] = []
        for index in offsets {
            guard visible.indices.contains(index) else { continue }
            ids.append(visible[index].id)
        }

        Task {
            for id in ids {
                await viewModel.deleteCRMLead(id: id)
            }
        }
    }

    private func stageColor(for stage: CRMLeadStage) -> Color {
        switch stage {
        case .newLead:
            return .blue
        case .contacted:
            return .teal
        case .onsiteScheduled:
            return .indigo
        case .proposalSent:
            return .orange
        case .won:
            return .green
        case .lost:
            return .red
        }
    }
}
