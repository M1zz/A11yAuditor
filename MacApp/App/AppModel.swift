import AppKit
import AuditKit
import Foundation
import Observation

struct LogLine: Identifiable, Hashable {
    enum Kind { case step, crawler, log, error }
    let id = UUID()
    let kind: Kind
    let text: String
}

struct RunSummary: Identifiable, Hashable {
    let directory: URL
    let bundleID: String
    let date: Date
    let screens: Int
    let critical: Int
    let total: Int
    var id: URL { directory }
}

struct LoadedReport: Hashable {
    let report: AuditReport
    let directory: URL
    var htmlURL: URL { directory.appendingPathComponent("report.html") }
}

enum SidebarItem: Hashable {
    case newAudit
    case run(URL)
}

@MainActor
@Observable
final class AppModel {
    enum SourceKind: String, CaseIterable, Identifiable {
        case project = "Xcode project"
        case app = ".app bundle"
        case installed = "Installed app"
        var id: String { rawValue }

        var title: LocalizedStringResource {
            switch self {
            case .project: return "Xcode project"
            case .app: return ".app bundle"
            case .installed: return "Installed app"
            }
        }
    }

    /// Something the user still has to provide before an audit can start, in the order they should do it.
    enum Requirement: Hashable, Identifiable {
        case toolRoot, project, scheme, appBundle, bundleID, simulator, userGroup
        var id: Self { self }
    }

    // Form
    var sourceKind: SourceKind = .project
    var projectURL: URL? { didSet { Task { await loadSchemes() } } }
    var schemes: [String] = []
    var isLoadingSchemes = false
    var scheme = ""
    var configuration = "Debug"
    var appURL: URL?
    var installedBundleID = ""
    var simulators: [Simulator] = []
    var simulatorID: String?
    var config = CrawlerConfig()
    var denyText = CrawlerConfig.defaultDenyKeywords.joined(separator: ", ")
    var launchArgumentsText = ""
    var disableSigning = false
    var rebuildRunner = false
    /// Who the audit is for. Persisted so the choice sticks between runs.
    var selectedGroups: Set<UserGroup> = AppModel.loadGroups() {
        didSet { UserDefaults.standard.set(selectedGroups.map(\.rawValue).sorted(), forKey: "selectedGroups") }
    }

    private static func loadGroups() -> Set<UserGroup> {
        guard let saved = UserDefaults.standard.stringArray(forKey: "selectedGroups") else { return Set(UserGroup.allCases) }
        return Set(saved.compactMap(UserGroup.init(rawValue:)))
    }

    // Run state
    var isRunning = false
    var currentStep = ""
    var screensFound = 0
    var log: [LogLine] = []
    var errorMessage: String?

    // Navigation / history
    var selection: SidebarItem? = .newAudit
    var runs: [RunSummary] = []
    var loaded: LoadedReport?

    // Settings (persisted)
    var toolRootOverride: String = UserDefaults.standard.string(forKey: "toolRootOverride") ?? "" {
        didSet { UserDefaults.standard.set(toolRootOverride, forKey: "toolRootOverride") }
    }

    /// Audits that finished successfully. The first-run tip hides once this reaches `firstRunTipLimit`.
    var completedAuditCount: Int = UserDefaults.standard.integer(forKey: "completedAuditCount") {
        didSet { UserDefaults.standard.set(completedAuditCount, forKey: "completedAuditCount") }
    }
    static let firstRunTipLimit = 2

    /// Show the "First time? Try the demo app" tip only to new users.
    var showFirstRunTip: Bool {
        demoProjectURL != nil && max(completedAuditCount, runs.count) < Self.firstRunTipLimit
    }

    private var runTask: Task<Void, Never>?

    var toolRoot: URL? {
        if !toolRootOverride.isEmpty { return URL(fileURLWithPath: toolRootOverride) }
        if let embedded = Bundle.main.object(forInfoDictionaryKey: "A11YToolRoot") as? String, !embedded.isEmpty,
           FileManager.default.fileExists(atPath: embedded + "/project.yml") {
            return URL(fileURLWithPath: embedded)
        }
        return AuditPaths.locateToolRoot(startingAt: [Bundle.main.bundleURL])
    }

    var isWorkspace: Bool { projectURL?.pathExtension == "xcworkspace" }

    /// What's still missing, shown next to the disabled Start button.
    var missingRequirements: [Requirement] {
        var missing: [Requirement] = []
        if toolRoot == nil { missing.append(.toolRoot) }
        switch sourceKind {
        case .project:
            if projectURL == nil { missing.append(.project) }
            else if scheme.trimmingCharacters(in: .whitespaces).isEmpty && !isLoadingSchemes { missing.append(.scheme) }
        case .app:
            if appURL == nil { missing.append(.appBundle) }
        case .installed:
            if installedBundleID.trimmingCharacters(in: .whitespaces).isEmpty { missing.append(.bundleID) }
        }
        if simulatorID == nil { missing.append(.simulator) }
        if selectedGroups.isEmpty { missing.append(.userGroup) }
        return missing
    }

    var isTargetReady: Bool {
        !missingRequirements.contains { [.project, .scheme, .appBundle, .bundleID].contains($0) } && !isLoadingSchemes
    }

    var canStart: Bool {
        !isRunning && !isLoadingSchemes && missingRequirements.isEmpty
    }

    /// The bundled demo project (generated by `make project`), if present.
    var demoProjectURL: URL? {
        guard let url = toolRoot?.appendingPathComponent("A11yAuditor.xcodeproj"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Fill the form with the intentionally broken demo app so a first-time user can try a run.
    func useDemoApp() {
        guard let demoProjectURL else { return }
        sourceKind = .project
        scheme = "A11yDemo"
        configuration = "Debug"
        projectURL = demoProjectURL
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        await loadSimulators()
        loadRuns()
    }

    func loadSimulators() async {
        do {
            simulators = try await SimulatorService.available()
            if simulatorID == nil || !simulators.contains(where: { $0.udid == simulatorID }) {
                simulatorID = SimulatorService.preferred(from: simulators)?.udid
            }
        } catch {
            errorMessage = "Could not list simulators: \(error.localizedDescription)"
        }
    }

    func loadSchemes() async {
        guard let projectURL else { schemes = []; return }
        isLoadingSchemes = true
        defer { isLoadingSchemes = false }
        let list = (try? await AppBuilder.listSchemes(project: projectURL, isWorkspace: isWorkspace)) ?? []
        schemes = list
        if !list.contains(scheme) {
            // Prefer a scheme named like the project.
            let base = projectURL.deletingPathExtension().lastPathComponent
            scheme = list.first { $0 == base } ?? list.first ?? ""
        }
    }

    func loadRuns() {
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: AuditPaths.runsRoot, includingPropertiesForKeys: nil)) ?? []
        runs = dirs.compactMap { dir in
            guard let report = try? AuditJSON.loadReport(from: dir.appendingPathComponent("report.json")) else { return nil }
            return RunSummary(
                directory: dir, bundleID: report.bundleID, date: report.startedAt,
                screens: report.screens.count, critical: report.count(.critical), total: report.allIssues.count
            )
        }
        .sorted { $0.date > $1.date }
    }

    func open(_ directory: URL) {
        do {
            let report = try AuditJSON.loadReport(from: directory.appendingPathComponent("report.json"))
            loaded = LoadedReport(report: report, directory: directory)
        } catch {
            errorMessage = "Could not open report: \(error.localizedDescription)"
            loaded = nil
        }
    }

    /// Moves a report folder to the Trash (recoverable from Finder) and updates the sidebar.
    func deleteRun(_ directory: URL) {
        do {
            try FileManager.default.trashItem(at: directory, resultingItemURL: nil)
        } catch {
            errorMessage = String(localized: "Could not delete the report: \(error.localizedDescription)")
            return
        }
        if loaded?.directory == directory { loaded = nil }
        if selection == .run(directory) { selection = .newAudit }
        loadRuns()
    }

    // MARK: - Running

    func start() {
        guard canStart, let toolRoot else { return }

        let source: AuditOptions.AppSource
        switch sourceKind {
        case .project:
            guard let projectURL else { return }
            source = .project(url: projectURL, scheme: scheme, isWorkspace: isWorkspace, configuration: configuration)
        case .app:
            guard let appURL else { return }
            source = .prebuilt(appURL)
        case .installed:
            source = .installed(bundleID: installedBundleID.trimmingCharacters(in: .whitespaces))
        }

        var crawler = config
        crawler.apply(groups: selectedGroups)
        crawler.denyKeywords = denyText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        crawler.launchArguments = launchArgumentsText.split(separator: " ").map(String.init)

        let hint: String
        switch source {
        case let .project(_, scheme, _, _): hint = scheme
        case let .prebuilt(url): hint = url.deletingPathExtension().lastPathComponent
        case let .installed(id): hint = id
        }
        let outDir = AuditPaths.newRunDirectory(bundleHint: hint)

        let options = AuditOptions(
            appSource: source, simulatorUDID: simulatorID, crawler: crawler, outputDirectory: outDir,
            toolRoot: toolRoot, rebuildRunner: rebuildRunner, disableCodeSigning: disableSigning
        )

        isRunning = true
        errorMessage = nil
        log = []
        screensFound = 0
        currentStep = "Starting…"

        runTask = Task { [weak self] in
            do {
                let outcome = try await AuditSession.run(options) { event in
                    Task { @MainActor in self?.handle(event) }
                }
                await MainActor.run {
                    guard let self else { return }
                    self.isRunning = false
                    self.completedAuditCount += 1
                    self.loadRuns()
                    self.loaded = LoadedReport(report: outcome.report, directory: outcome.directory)
                    self.selection = .run(outcome.directory)
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.isRunning = false
                    if Task.isCancelled || error is CancellationError {
                        self.append(.step, "Cancelled.")
                    } else {
                        let message = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                        self.errorMessage = message
                        self.append(.error, message)
                    }
                    // A partial report may still exist.
                    if FileManager.default.fileExists(atPath: outDir.appendingPathComponent("report.json").path) {
                        _ = try? AuditSession.rerender(directory: outDir)
                        self.loadRuns()
                    }
                }
            }
        }
    }

    func cancel() {
        runTask?.cancel()
    }

    private func handle(_ event: AuditEvent) {
        switch event {
        case let .step(s):
            currentStep = s
            append(.step, s)
        case let .crawler(s):
            if s.hasPrefix("Screen ") { screensFound += 1 }
            append(.crawler, s)
        case let .log(s):
            append(.log, s)
        }
    }

    private func append(_ kind: LogLine.Kind, _ text: String) {
        log.append(LogLine(kind: kind, text: text))
        if log.count > 4000 { log.removeFirst(log.count - 4000) }
    }

    // MARK: - Finder helpers

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    func openInBrowser(_ url: URL) { NSWorkspace.shared.open(url) }
}
