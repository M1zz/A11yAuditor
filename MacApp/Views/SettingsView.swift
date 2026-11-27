import AuditKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Tool") {
                LabeledContent("A11yAuditor repo") {
                    HStack {
                        Text(model.toolRoot?.path ?? "Not found")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(model.toolRoot == nil ? .red : .secondary)
                        Button("Choose…") { picking = true }
                    }
                }
                if !model.toolRootOverride.isEmpty {
                    Button("Use built-in location") { model.toolRootOverride = "" }
                }
                Text("The folder containing project.yml and Runner/. The crawler runner is built from it once and cached.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Storage") {
                LabeledContent("Reports", value: AuditPaths.runsRoot.path)
                LabeledContent("Build cache", value: AuditPaths.cacheRoot.path)
                Button("Clear build cache") {
                    try? FileManager.default.removeItem(at: AuditPaths.cacheRoot)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { model.toolRootOverride = url.path }
        }
    }
}
