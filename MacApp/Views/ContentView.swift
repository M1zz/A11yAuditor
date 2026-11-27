import AuditKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.selection) {
                Section {
                    Label(model.isRunning ? "Running…" : "New Audit", systemImage: model.isRunning ? "hourglass" : "plus.magnifyingglass")
                        .tag(SidebarItem.newAudit)
                }
                Section("Reports") {
                    if model.runs.isEmpty {
                        Text("No audits yet").foregroundStyle(.secondary)
                    }
                    ForEach(model.runs) { run in
                        RunRow(run: run).tag(SidebarItem.run(run.directory))
                            .contextMenu {
                                Button("Reveal in Finder") { model.reveal(run.directory) }
                                Button("Open HTML Report") { model.openInBrowser(run.directory.appendingPathComponent("report.html")) }
                            }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            .toolbar {
                ToolbarItem {
                    Button { model.loadRuns() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                }
            }
        } detail: {
            switch model.selection {
            case .run(let dir):
                Group {
                    if let loaded = model.loaded, loaded.directory == dir {
                        ReportView(loaded: loaded)
                    } else {
                        ProgressView().task(id: dir) { model.open(dir) }
                    }
                }
            default:
                if model.isRunning || !model.log.isEmpty {
                    RunConsoleView()
                } else {
                    NewAuditView()
                }
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil && !model.isRunning && model.selection != .newAudit },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct RunRow: View {
    let run: RunSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(run.bundleID).lineLimit(1)
            HStack(spacing: 6) {
                Text(run.date, format: .dateTime.month().day().hour().minute())
                Text("·")
                Text("\(run.screens) screens")
                if run.critical > 0 {
                    Text("\(run.critical) critical").foregroundStyle(.red)
                } else {
                    Text("\(run.total) issues")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
