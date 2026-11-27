import AuditKit
import SwiftUI
import UniformTypeIdentifiers

struct NewAuditView: View {
    @Environment(AppModel.self) private var model
    private enum ImportTarget { case project, app }
    // A view may only carry one working .fileImporter, so one importer serves both pickers.
    @State private var importTarget: ImportTarget = .project
    @State private var showImporter = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Target app") {
                Picker("Source", selection: $model.sourceKind) {
                    ForEach(AppModel.SourceKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch model.sourceKind {
                case .project:
                    LabeledContent("Project") {
                        HStack {
                            Text(model.projectURL?.lastPathComponent ?? "None").foregroundStyle(model.projectURL == nil ? .secondary : .primary)
                            Button("Choose…") { importTarget = .project; showImporter = true }
                        }
                    }
                    if model.schemes.isEmpty {
                        TextField("Scheme", text: $model.scheme)
                    } else {
                        Picker("Scheme", selection: $model.scheme) {
                            ForEach(model.schemes, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    TextField("Configuration", text: $model.configuration)
                    Toggle("Build without code signing", isOn: $model.disableSigning)
                case .app:
                    LabeledContent("Simulator .app") {
                        HStack {
                            Text(model.appURL?.lastPathComponent ?? "None").foregroundStyle(model.appURL == nil ? .secondary : .primary)
                            Button("Choose…") { importTarget = .app; showImporter = true }
                        }
                    }
                case .installed:
                    TextField("Bundle ID", text: $model.installedBundleID, prompt: Text("com.example.MyApp"))
                }

                HStack {
                    Picker("Simulator", selection: $model.simulatorID) {
                        ForEach(model.simulators) { sim in
                            Text(sim.displayName + (sim.isBooted ? " — Booted" : "")).tag(Optional(sim.udid))
                        }
                    }
                    Button {
                        Task { await model.loadSimulators() }
                    } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Reload simulators")
                }
            }

            Section("Crawl") {
                Stepper("Max screens: \(model.config.maxScreens)", value: $model.config.maxScreens, in: 1...200)
                Stepper("Max depth: \(model.config.maxDepth)", value: $model.config.maxDepth, in: 1...20)
                Stepper("Taps per screen: \(model.config.maxActionsPerScreen)", value: $model.config.maxActionsPerScreen, in: 1...100)
                Stepper("List cells per screen: \(model.config.maxCellsPerScreen)", value: $model.config.maxCellsPerScreen, in: 0...20)
                Stepper("Time budget: \(Int(model.config.timeBudgetSeconds / 60)) min",
                        value: $model.config.timeBudgetSeconds, in: 60...7200, step: 60)
                Picker("System permission alerts", selection: $model.config.alertPolicy) {
                    Text("Allow").tag(AlertPolicy.allow)
                    Text("Don't Allow").tag(AlertPolicy.deny)
                }
                TextField("Launch arguments", text: $model.launchArgumentsText, prompt: Text("-UITestSkipLogin -AppleLanguages (ko)"))
                VStack(alignment: .leading) {
                    Text("Never tap elements containing")
                    TextEditor(text: $model.denyText)
                        .font(.callout.monospaced())
                        .frame(minHeight: 54)
                        .accessibilityLabel("Deny keywords, comma separated")
                }
            }

            Section("Checks") {
                ForEach(CrawlerConfig.allAppleAuditTypes, id: \.self) { type in
                    Toggle(Self.auditTitle(type), isOn: Binding(
                        get: { model.config.appleAuditTypes.contains(type) },
                        set: { on in
                            if on { model.config.appleAuditTypes.append(type) }
                            else { model.config.appleAuditTypes.removeAll { $0 == type } }
                        }
                    ))
                }
                Toggle("A11y Auditor rules (labels, 44 pt targets, duplicates)", isOn: $model.config.runCustomRules)
                if model.config.runCustomRules {
                    Stepper("Minimum touch target: \(Int(model.config.minTouchTarget)) pt",
                            value: $model.config.minTouchTarget, in: 24...64)
                }
            }

            Section {
                if model.toolRoot == nil {
                    Label("A11yAuditor repo not found. Set it in Settings (⌘,).", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                Toggle("Rebuild crawler runner", isOn: $model.rebuildRunner)
                HStack {
                    Spacer()
                    Button {
                        model.start()
                    } label: {
                        Label("Start Audit", systemImage: "play.fill").frame(minWidth: 140)
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("New Audit")
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: importTarget == .app ? [.applicationBundle] : [.xcodeProject, .xcodeWorkspace]
        ) { result in
            guard case let .success(url) = result else { return }
            switch importTarget {
            case .app: model.appURL = url
            case .project: model.projectURL = url
            }
        }
    }

    static func auditTitle(_ type: String) -> String {
        switch type {
        case "contrast": return "Contrast (Xcode)"
        case "elementDetection": return "Element detection (Xcode)"
        case "hitRegion": return "Hit region (Xcode)"
        case "sufficientElementDescription": return "Element description (Xcode)"
        case "dynamicType": return "Dynamic Type (Xcode, slower)"
        case "textClipped": return "Clipped text (Xcode)"
        case "trait": return "Traits (Xcode)"
        default: return type
        }
    }
}

extension UTType {
    static let xcodeProject = UTType(filenameExtension: "xcodeproj", conformingTo: .package) ?? .package
    static let xcodeWorkspace = UTType(filenameExtension: "xcworkspace", conformingTo: .package) ?? .package
}
