import AuditKit
import SwiftUI
import UniformTypeIdentifiers

struct NewAuditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    private enum ImportTarget { case project, app }
    // A view may only carry one working .fileImporter, so one importer serves both pickers.
    @State private var importTarget: ImportTarget = .project
    @State private var showImporter = false
    @State private var showAdvanced = false

    private var step1State: StepState { model.isTargetReady ? .done : .current }
    private var step2State: StepState {
        model.simulatorID != nil ? .done : (model.isTargetReady ? .current : .upcoming)
    }
    private var step3State: StepState {
        if !model.selectedGroups.isEmpty { return .done }
        return model.isTargetReady && model.simulatorID != nil ? .current : .upcoming
    }

    var body: some View {
        @Bindable var model = model
        Form {
            if model.toolRoot == nil {
                Section {
                    Label("The A11yAuditor folder wasn't found. Choose it in Settings first.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("Open Settings…") { openSettings() }
                }
            }

            // MARK: Step 1
            Section {
                if model.showFirstRunTip {
                    HStack(spacing: 12) {
                        Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                            .accessibilityHidden(true)
                        Text("First time? Try the demo app first. It has accessibility problems on purpose.")
                        Spacer()
                        Button("Use Demo App") { model.useDemoApp() }
                    }
                }

                Picker("Source", selection: $model.sourceKind) {
                    ForEach(AppModel.SourceKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                switch model.sourceKind {
                case .project:
                    LabeledContent("Project") {
                        HStack {
                            if let url = model.projectURL {
                                Text(verbatim: url.lastPathComponent)
                            } else {
                                Text("Not chosen").foregroundStyle(.secondary)
                            }
                            Button("Choose…") { chooseProject() }
                        }
                    }
                    if model.projectURL == nil {
                        EmptyView()
                    } else if model.isLoadingSchemes {
                        LabeledContent("Scheme") {
                            HStack { ProgressView().controlSize(.small); Text("Loading schemes…") }
                        }
                    } else if model.schemes.isEmpty {
                        TextField("Scheme", text: $model.scheme)
                    } else {
                        Picker("Scheme", selection: $model.scheme) {
                            ForEach(model.schemes, id: \.self) { Text(verbatim: $0).tag($0) }
                        }
                    }
                case .app:
                    LabeledContent("Simulator .app") {
                        HStack {
                            if let url = model.appURL {
                                Text(verbatim: url.lastPathComponent)
                            } else {
                                Text("Not chosen").foregroundStyle(.secondary)
                            }
                            Button("Choose…") { chooseApp() }
                        }
                    }
                case .installed:
                    TextField("Bundle ID", text: $model.installedBundleID, prompt: Text(verbatim: "com.example.MyApp"))
                }
            } header: {
                StepHeader(number: 1, title: "Choose the app to check", state: step1State)
            }

            // MARK: Step 2
            Section {
                HStack {
                    Picker("Simulator", selection: $model.simulatorID) {
                        if model.simulatorID == nil { Text("Not chosen").tag(String?.none) }
                        ForEach(model.simulators) { sim in
                            Text(verbatim: sim.displayName + (sim.isBooted ? " — Booted" : "")).tag(Optional(sim.udid))
                        }
                    }
                    Button {
                        Task { await model.loadSimulators() }
                    } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Reload simulators")
                }
                if model.simulators.isEmpty {
                    Text("No iOS 17 or later simulator found. Add one in Xcode › Settings › Components.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                StepHeader(number: 2, title: "Choose a simulator", state: step2State)
            }

            // MARK: Step 3
            Section {
                UserGroupPicker()
            } header: {
                HStack {
                    StepHeader(number: 3, title: "Who are you checking for?", state: step3State)
                    Spacer()
                    if model.selectedGroups.count < UserGroup.allCases.count {
                        Button("Select All") { model.selectedGroups = Set(UserGroup.allCases) }
                    } else {
                        Button("Deselect All") { model.selectedGroups = [] }
                    }
                }
            }

            // MARK: Step 4 (optional)
            Section {
                DisclosureGroup(isExpanded: $showAdvanced) {
                    advancedSettings
                } label: {
                    Text("Advanced settings (the defaults work fine)")
                }
            } header: {
                StepHeader(number: 4, title: "Adjust settings if needed", state: .optional)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("New Audit")
        .safeAreaInset(edge: .bottom, spacing: 0) { startBar }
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

    // MARK: - Start bar (always visible)

    private var startBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    if model.canStart {
                        Label("Ready. Press Start Audit.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.body.weight(.semibold))
                    } else if model.isLoadingSchemes {
                        Label("Reading the project…", systemImage: "hourglass")
                    } else {
                        Text("To start, you still need to:").font(.body.weight(.semibold))
                        ForEach(model.missingRequirements) { req in
                            todoRow(req)
                        }
                    }
                }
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
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .background(.bar)
    }

    @ViewBuilder
    private func todoRow(_ req: AppModel.Requirement) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "circle").foregroundStyle(.orange).accessibilityHidden(true)
            switch req {
            case .toolRoot:
                Text("Set the A11yAuditor folder")
                Button("Open Settings…") { openSettings() }
            case .project:
                Text("Choose an Xcode project")
                Button("Choose…") { chooseProject() }
            case .scheme:
                Text("Enter a scheme in Step 1")
            case .appBundle:
                Text("Choose a simulator .app")
                Button("Choose…") { chooseApp() }
            case .bundleID:
                Text("Enter a bundle ID in Step 1")
            case .simulator:
                Text("Choose a simulator in Step 2")
            case .userGroup:
                Text("Pick at least one group in Step 3")
                Button("Select All") { model.selectedGroups = Set(UserGroup.allCases) }
            }
        }
    }

    private func chooseProject() { importTarget = .project; showImporter = true }
    private func chooseApp() { importTarget = .app; showImporter = true }

    // MARK: - Advanced

    @ViewBuilder
    private var advancedSettings: some View {
        @Bindable var model = model
        if model.sourceKind == .project {
            TextField("Configuration", text: $model.configuration)
            Toggle("Build without code signing", isOn: $model.disableSigning)
        }

        Text("Crawl").font(.headline).padding(.top, 8)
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
        TextField("Launch arguments", text: $model.launchArgumentsText, prompt: Text(verbatim: "-UITestSkipLogin -AppleLanguages (ko)"))
        Text("If your app has a login screen, add a launch argument that skips it.")
            .foregroundStyle(.secondary)
        VStack(alignment: .leading) {
            Text("Never tap elements containing")
            TextEditor(text: $model.denyText)
                .font(.body.monospaced())
                .frame(minHeight: 54)
                .accessibilityLabel("Deny keywords, comma separated")
        }

        Toggle("Rebuild crawler runner", isOn: $model.rebuildRunner)
    }
}

// MARK: - Step header

enum StepState { case current, done, upcoming, optional }

struct StepHeader: View {
    let number: Int
    let title: LocalizedStringKey
    let state: StepState

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(fill).frame(width: 26, height: 26)
                if state == .done {
                    Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(.white)
                } else {
                    Text(verbatim: "\(number)").font(.body.weight(.bold))
                        .foregroundStyle(state == .current ? .white : .secondary)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("Step \(number)").font(.body).foregroundStyle(.secondary)
                Text(title).font(.title3.weight(.semibold))
                    .foregroundStyle(state == .upcoming ? .secondary : .primary)
            }
            if state == .optional {
                Text("Optional").font(.body).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
        .textCase(nil)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityValue(accessibilityState)
    }

    private var fill: Color {
        switch state {
        case .current: return .accentColor
        case .done: return .green
        case .upcoming, .optional: return Color.secondary.opacity(0.2)
        }
    }

    private var accessibilityState: Text {
        switch state {
        case .current: return Text("Current step")
        case .done: return Text("Done")
        case .upcoming: return Text("Not yet")
        case .optional: return Text("Optional")
        }
    }
}

extension UTType {
    static let xcodeProject = UTType(filenameExtension: "xcodeproj", conformingTo: .package) ?? .package
    static let xcodeWorkspace = UTType(filenameExtension: "xcworkspace", conformingTo: .package) ?? .package
}
