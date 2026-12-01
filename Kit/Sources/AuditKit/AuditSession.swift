@_exported import AuditModel
import Foundation

public enum AuditPaths {
    public static var cacheRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("A11yAuditor", isDirectory: true)
    }

    public static var runsRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("A11yAuditor/Runs", isDirectory: true)
    }

    public static func newRunDirectory(in parent: URL = runsRoot, bundleHint: String = "run") -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let safe = bundleHint.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        return parent.appendingPathComponent("\(f.string(from: Date()))-\(safe)", isDirectory: true)
    }

    /// Finds the repository root (folder with project.yml + Runner/) walking up from `start`.
    public static func locateToolRoot(startingAt starts: [URL]) -> URL? {
        let fm = FileManager.default
        for start in starts {
            var dir = start.standardizedFileURL
            for _ in 0..<12 {
                let spec = dir.appendingPathComponent("project.yml")
                let runner = dir.appendingPathComponent("Runner/AuditRunnerUITests")
                if fm.fileExists(atPath: spec.path) && fm.fileExists(atPath: runner.path) { return dir }
                let parent = dir.deletingLastPathComponent()
                if parent.path == dir.path { break }
                dir = parent
            }
        }
        return nil
    }
}

public struct AuditOptions: Sendable {
    public enum AppSource: Sendable, Hashable {
        /// Build an .xcodeproj / .xcworkspace scheme for the simulator first.
        case project(url: URL, scheme: String, isWorkspace: Bool, configuration: String)
        /// An already-built simulator .app bundle.
        case prebuilt(URL)
        /// Already installed on the chosen simulator.
        case installed(bundleID: String)
    }

    public var appSource: AppSource
    public var simulatorUDID: String?
    public var crawler: CrawlerConfig
    public var outputDirectory: URL
    public var toolRoot: URL
    public var rebuildRunner: Bool
    public var disableCodeSigning: Bool
    public var language: ReportLanguage

    public init(
        appSource: AppSource,
        simulatorUDID: String? = nil,
        crawler: CrawlerConfig = CrawlerConfig(),
        outputDirectory: URL,
        toolRoot: URL,
        rebuildRunner: Bool = false,
        disableCodeSigning: Bool = false,
        language: ReportLanguage = .current
    ) {
        self.language = language
        self.appSource = appSource
        self.simulatorUDID = simulatorUDID
        self.crawler = crawler
        self.outputDirectory = outputDirectory
        self.toolRoot = toolRoot
        self.rebuildRunner = rebuildRunner
        self.disableCodeSigning = disableCodeSigning
    }
}

public enum AuditEvent: Sendable {
    case step(String)
    /// A line printed by the on-device crawler (`[A11Y]` prefix stripped).
    case crawler(String)
    case log(String)
}

public struct AuditOutcome: Sendable {
    public var report: AuditReport
    public var directory: URL
    public var reportJSON: URL
    public var html: URL
    public var markdown: URL
    public var testRunnerExitCode: Int32
}

public enum AuditError: Error, LocalizedError {
    case noSimulator
    case simulatorNotFound(String)
    case appNotInstalled(String)
    case noReport(logTail: String)

    public var errorDescription: String? {
        switch self {
        case .noSimulator:
            return "No iOS \(SimulatorService.minimumMajorVersion)+ simulator found. Install one in Xcode › Settings › Platforms."
        case let .simulatorNotFound(udid):
            return "Simulator \(udid) is not available."
        case let .appNotInstalled(id):
            return "\(id) is not installed on the selected simulator."
        case let .noReport(tail):
            return "The crawler did not produce report.json.\n\n\(tail)"
        }
    }
}

public enum AuditSession {
    public static func run(_ options: AuditOptions, events: @escaping @Sendable (AuditEvent) -> Void) async throws -> AuditOutcome {
        let logLine: @Sendable (String) -> Void = { events(.log($0)) }
        let fm = FileManager.default

        // 1. Simulator
        events(.step("Preparing simulator"))
        let sims = try await SimulatorService.available()
        let sim: Simulator
        if let udid = options.simulatorUDID {
            guard let s = sims.first(where: { $0.udid == udid }) else { throw AuditError.simulatorNotFound(udid) }
            sim = s
        } else {
            guard let s = SimulatorService.preferred(from: sims) else { throw AuditError.noSimulator }
            sim = s
        }
        events(.log("Using \(sim.displayName) [\(sim.udid)]"))
        try await SimulatorService.boot(sim)

        // 2. Target app
        let bundleID: String
        switch options.appSource {
        case let .project(url, scheme, isWorkspace, configuration):
            events(.step("Building \(scheme)"))
            let built = try await AppBuilder.build(
                project: url, isWorkspace: isWorkspace, scheme: scheme, configuration: configuration,
                simulator: sim, derivedData: AuditPaths.cacheRoot.appendingPathComponent("TargetDerivedData"),
                disableCodeSigning: options.disableCodeSigning, onLine: logLine
            )
            events(.step("Installing \(built.bundleID)"))
            try await SimulatorService.install(built.url, on: sim)
            bundleID = built.bundleID
        case let .prebuilt(appURL):
            bundleID = try AppBuilder.bundleIdentifier(of: appURL)
            events(.step("Installing \(bundleID)"))
            try await SimulatorService.install(appURL, on: sim)
        case let .installed(id):
            guard await SimulatorService.isInstalled(id, on: sim) else { throw AuditError.appNotInstalled(id) }
            bundleID = id
        }
        await SimulatorService.terminate(bundleID, on: sim)

        // 3. Runner
        events(.step("Preparing crawler runner"))
        let xctestrun = try await RunnerBuilder.buildForTesting(
            toolRoot: options.toolRoot, simulator: sim,
            derivedData: AuditPaths.cacheRoot.appendingPathComponent("RunnerDerivedData"),
            force: options.rebuildRunner, onLine: logLine
        )

        // 4. Config
        let outDir = options.outputDirectory
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        var config = options.crawler
        config.bundleID = bundleID
        config.outputDirectory = outDir.path
        config.deviceName = sim.name
        config.osVersion = sim.runtimeName
        let configURL = outDir.appendingPathComponent("config.json")
        try AuditJSON.write(config, to: configURL)

        let fallback = URL(fileURLWithPath: CrawlerConfig.fallbackPath)
        try? fm.createDirectory(at: fallback.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: fallback)
        try? fm.copyItem(at: configURL, to: fallback)

        // The patched copy must sit next to the original: paths inside are relative to __TESTROOT__.
        let env = [CrawlerConfig.environmentKey: configURL.path]
        var runFile = xctestrun.deletingLastPathComponent()
            .appendingPathComponent("A11yPatched-\(UUID().uuidString.prefix(8)).xctestrun")
        do {
            try RunnerBuilder.injectEnvironment(env, into: xctestrun, writingTo: runFile)
        } catch {
            events(.log("Could not patch xctestrun (\(error.localizedDescription)); relying on TEST_RUNNER_ env."))
            runFile = xctestrun
        }
        defer { if runFile != xctestrun { try? fm.removeItem(at: runFile) } }

        // 5. Crawl
        events(.step("Crawling \(bundleID)"))
        // Serve the runner's Light/Dark Mode requests while it crawls, then put the simulator back.
        let originalAppearance = await SimulatorService.appearance(of: sim)
        let requestURL = outDir.appendingPathComponent(AppearanceRequest.fileName)
        let appearanceServer = Task {
            while !Task.isCancelled {
                if let wanted = try? String(contentsOf: requestURL, encoding: .utf8) {
                    let value = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
                    if ["light", "dark"].contains(value) { await SimulatorService.setAppearance(value, on: sim) }
                    try? FileManager.default.removeItem(at: requestURL)
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        defer { appearanceServer.cancel() }
        let result = try await Shell.run(
            "xcodebuild",
            [
                "test-without-building",
                "-xctestrun", runFile.path,
                "-destination", "id=\(sim.udid)",
                "-only-testing:\(RunnerBuilder.testIdentifier)",
                "-resultBundlePath", outDir.appendingPathComponent("Runner.xcresult").path,
            ],
            environment: ["TEST_RUNNER_\(CrawlerConfig.environmentKey)": configURL.path],
            // The test may "fail" on stray query failures; report.json is the source of truth.
            allowFailure: true,
            outputLimit: 512 * 1024,
            onLine: { line in
                if let r = line.range(of: "[A11Y] ") {
                    events(.crawler(String(line[r.upperBound...])))
                } else {
                    events(.log(line))
                }
            }
        )
        try? fm.removeItem(at: fallback)
        appearanceServer.cancel()
        try? fm.removeItem(at: requestURL)
        if let originalAppearance { await SimulatorService.setAppearance(originalAppearance, on: sim) }

        // 6. Reports
        let reportURL = outDir.appendingPathComponent("report.json")
        guard fm.fileExists(atPath: reportURL.path) else {
            throw AuditError.noReport(logTail: String(result.output.suffix(4000)))
        }
        events(.step("Rendering report"))
        let report = try AuditJSON.loadReport(from: reportURL)
        let html = outDir.appendingPathComponent("report.html")
        let md = outDir.appendingPathComponent("report.md")
        try HTMLReportRenderer(language: options.language).render(report).write(to: html, atomically: true, encoding: .utf8)
        try MarkdownReportRenderer(language: options.language).render(report).write(to: md, atomically: true, encoding: .utf8)

        return AuditOutcome(
            report: report, directory: outDir, reportJSON: reportURL,
            html: html, markdown: md, testRunnerExitCode: result.status
        )
    }

    /// Re-render HTML/Markdown for an existing run directory (e.g. after a partial/aborted crawl).
    public static func rerender(directory: URL) throws -> AuditOutcome {
        let reportURL = directory.appendingPathComponent("report.json")
        let report = try AuditJSON.loadReport(from: reportURL)
        let html = directory.appendingPathComponent("report.html")
        let md = directory.appendingPathComponent("report.md")
        try HTMLReportRenderer().render(report).write(to: html, atomically: true, encoding: .utf8)
        try MarkdownReportRenderer().render(report).write(to: md, atomically: true, encoding: .utf8)
        return AuditOutcome(report: report, directory: directory, reportJSON: reportURL, html: html, markdown: md, testRunnerExitCode: 0)
    }
}
