import AppCore
import SwiftUI

public struct ScanArchiveDashboardView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel

    public init(viewModel: LeadFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        List {
            Section("Search") {
                TextField("Search name / phone / address / category", text: $viewModel.archiveSearchText)
            }

            Section("Archives (\(viewModel.archiveVisibleLeads.count))") {
                if viewModel.archiveVisibleLeads.isEmpty {
                    Text("No matching archives.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.archiveVisibleLeads) { lead in
                        NavigationLink {
                            ScanArchiveDetailView(viewModel: viewModel, leadID: lead.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(lead.client.name.isEmpty ? "Unnamed Client" : lead.client.name)
                                    .font(.headline)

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

                                Text("Updated: \(lead.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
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
        .navigationTitle("Scan Archives")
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
        let visible = viewModel.archiveVisibleLeads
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
}
