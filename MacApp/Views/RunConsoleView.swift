import SwiftUI

struct RunConsoleView: View {
    @Environment(AppModel.self) private var model
    @State private var showBuildLog = false

    private var visibleLines: [LogLine] {
        showBuildLog ? model.log : model.log.filter { $0.kind != .log }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if model.isRunning { ProgressView().controlSize(.small) }
                VStack(alignment: .leading) {
                    Text(model.isRunning ? model.currentStep : "Finished").font(.headline)
                    Text("\(model.screensFound) screens audited").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Show build log", isOn: $showBuildLog).toggleStyle(.switch).controlSize(.small)
                if model.isRunning {
                    Button("Cancel", role: .cancel) { model.cancel() }
                } else {
                    Button("New Audit") { model.log = [] }
                }
            }
            .padding()

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(visibleLines) { line in
                            Text(line.text)
                                .font(line.kind == .step ? .body.bold() : .callout.monospaced())
                                .foregroundStyle(color(for: line.kind))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: model.log.count) {
                    if let last = visibleLines.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .navigationTitle("Audit")
    }

    private func color(for kind: LogLine.Kind) -> Color {
        switch kind {
        case .step: return .primary
        case .crawler: return .primary
        case .log: return .secondary
        case .error: return .red
        }
    }
}
