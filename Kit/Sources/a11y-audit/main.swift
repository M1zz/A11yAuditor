import AuditKit
import Foundation

// a11y-audit — crawl an iOS app on the simulator and report accessibility violations.

let usage = """
USAGE
  a11y-audit (--project X.xcodeproj | --workspace X.xcworkspace) --scheme NAME [options]
  a11y-audit --app Path/To/App.app [options]
  a11y-audit --bundle-id com.example.app [options]      # already installed on the simulator
  a11y-audit --list-devices
  a11y-audit --render <run-dir>                          # re-render HTML/MD from report.json

APP
  --configuration NAME     Build configuration (default: Debug)
  --no-signing             Pass CODE_SIGNING_ALLOWED=NO when building the app
  --device NAME|UDID       Simulator to use (default: booted iPhone, else newest iPhone, iOS 17+)

CRAWL
  --max-screens N          Stop after N distinct screens (default 30)
  --max-depth N            Max navigation depth (default 6)
  --max-actions N          Max taps tried per screen (default 25)
  --max-cells N            Max list cells tried per screen (default 3)
  --time-budget SECONDS    Overall crawl budget (default 600)
  --settle SECONDS         Wait after each tap (default 0.8)
  --deny "a,b,c"           Replace destructive-label deny list (default covers delete/logout/purchase/삭제/결제…)
  --deny-add "a,b"         Add to the default deny list
  --alerts allow|deny      How to answer system permission alerts (default allow)
  --launch-arg ARG         Launch argument for the app (repeatable), e.g. -UITestSkipLogin
  --launch-env KEY=VALUE   Launch environment variable (repeatable)

CHECKS
  --for LIST               Who to check for (comma list): blind, low-vision, color-vision, motor.
                           Picks the matching checks. Default: everyone. --audits overrides it.
  --audits LIST            Xcode audit types (comma list or "none"). Default: all of
                           contrast,elementDetection,hitRegion,sufficientElementDescription,dynamicType,textClipped,trait
  --min-target PT          Minimum touch target for the custom rule (default 44)
  --no-custom-rules        Only run Apple's performAccessibilityAudit
  --no-dark                Skip the Dark Mode contrast pass
  --no-large-text          Skip the pass at the largest accessibility text size

OUTPUT
  --out DIR                Output directory (default ./a11y-report/<timestamp>)
  --embed-screenshots      Inline screenshots into report.html (single portable file)
  --fail-on LEVEL          Exit 2 if any issue ≥ LEVEL: critical|warning|info|never (default never)
  --lang en|ko             Report language (default: your system language)
  --quiet                  Only print crawler progress, not xcodebuild output
  --verbose                Print every xcodebuild line

TOOL
  --tool-root DIR          A11yAuditor repo root (auto-detected from cwd / binary location)
  --rebuild-runner         Force rebuilding the crawler runner
"""

struct CLIError: Error, CustomStringConvertible {
    let description: String
}

struct Arguments {
    private var items: [String]
    init(_ argv: [String]) { items = argv }

    var isEmpty: Bool { items.isEmpty }

    mutating func flag(_ name: String) -> Bool {
        guard let i = items.firstIndex(of: name) else { return false }
        items.remove(at: i)
        return true
    }

    mutating func value(_ name: String) throws -> String? {
        guard let i = items.firstIndex(of: name) else { return nil }
        guard i + 1 < items.count else { throw CLIError(description: "\(name) needs a value") }
        let v = items[i + 1]
        items.removeSubrange(i...(i + 1))
        return v
    }

    mutating func values(_ name: String) throws -> [String] {
        var out: [String] = []
        while let v = try value(name) { out.append(v) }
        return out
    }

    mutating func int(_ name: String) throws -> Int? {
        guard let v = try value(name) else { return nil }
        guard let n = Int(v) else { throw CLIError(description: "\(name) expects an integer, got \(v)") }
        return n
    }

    mutating func double(_ name: String) throws -> Double? {
        guard let v = try value(name) else { return nil }
        guard let n = Double(v) else { throw CLIError(description: "\(name) expects a number, got \(v)") }
        return n
    }

    var leftovers: [String] { items }
}

func splitList(_ s: String) -> [String] {
    s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

func eprint(_ s: String) {
    FileHandle.standardError.write(Data((s + "\n").utf8))
}

func resolvePath(_ p: String) -> URL {
    let expanded = (p as NSString).expandingTildeInPath
    return URL(fileURLWithPath: expanded, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
}

func printSummary(_ outcome: AuditOutcome) {
    let r = outcome.report
    print("")
    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
    print(" \(r.bundleID) — \(r.screens.count) screens, \(r.allIssues.count) issues")
    print(" 🔴 critical \(r.count(.critical))   🟠 warning \(r.count(.warning))   🔵 info \(r.count(.info))")
    for (cat, n) in r.countsByCategory.prefix(6) {
        print("   · \(cat.displayName): \(n)")
    }
    let l = ReportLanguage.current
    print("")
    for section in ChecklistSection.allCases {
        print(" \(section.title(l))")
        for result in Checklist.evaluate(r, language: l).results(in: section) {
            print("   \(result.status.symbol) \(result.item.title(l)) — \(result.status.title(l)). \(result.summary)")
        }
    }
    print(" Report: \(outcome.html.path)")
    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
}

func runCLI() async -> Int32 {
    var args = Arguments(Array(CommandLine.arguments.dropFirst()))
    if args.isEmpty || args.flag("--help") || args.flag("-h") {
        print(usage)
        return 0
    }

    do {
        if args.flag("--list-devices") {
            let sims = try await SimulatorService.available()
            if sims.isEmpty { print("No iOS 17+ simulators available.") }
            for s in sims { print("\(s.isBooted ? "●" : "○") \(s.displayName)  \(s.udid)") }
            return 0
        }

        if let dir = try args.value("--render") {
            let outcome = try AuditSession.rerender(directory: resolvePath(dir))
            printSummary(outcome)
            return 0
        }

        // App source
        let project = try args.value("--project")
        let workspace = try args.value("--workspace")
        let scheme = try args.value("--scheme")
        let configuration = try args.value("--configuration") ?? "Debug"
        let appPath = try args.value("--app")
        let bundleID = try args.value("--bundle-id")

        let source: AuditOptions.AppSource
        if let path = workspace ?? project {
            guard let scheme else { throw CLIError(description: "--scheme is required with --project/--workspace") }
            source = .project(url: resolvePath(path), scheme: scheme, isWorkspace: workspace != nil, configuration: configuration)
        } else if let appPath {
            source = .prebuilt(resolvePath(appPath))
        } else if let bundleID {
            source = .installed(bundleID: bundleID)
        } else {
            throw CLIError(description: "Specify --project/--workspace + --scheme, --app, or --bundle-id")
        }

        // Crawler config
        var config = CrawlerConfig()
        if let v = try args.int("--max-screens") { config.maxScreens = v }
        if let v = try args.int("--max-depth") { config.maxDepth = v }
        if let v = try args.int("--max-actions") { config.maxActionsPerScreen = v }
        if let v = try args.int("--max-cells") { config.maxCellsPerScreen = v }
        if let v = try args.double("--time-budget") { config.timeBudgetSeconds = v }
        if let v = try args.double("--settle") { config.settleDelay = v }
        if let v = try args.double("--min-target") { config.minTouchTarget = v }
        if let v = try args.value("--deny") { config.denyKeywords = splitList(v) }
        if let v = try args.value("--deny-add") { config.denyKeywords += splitList(v) }
        if let v = try args.value("--alerts") {
            guard let p = AlertPolicy(rawValue: v) else { throw CLIError(description: "--alerts must be allow or deny") }
            config.alertPolicy = p
        }
        if let v = try args.value("--for") {
            var groups = Set<UserGroup>()
            for name in splitList(v) {
                guard let g = UserGroup(rawValue: name) else {
                    throw CLIError(description: "Unknown --for group \(name). Use: \(UserGroup.allCases.map(\.rawValue).joined(separator: ", "))")
                }
                groups.insert(g)
            }
            config.apply(groups: groups)
        }
        if let v = try args.value("--audits") {
            let list = v == "none" ? [] : splitList(v)
            let unknown = list.filter { !CrawlerConfig.allAppleAuditTypes.contains($0) }
            guard unknown.isEmpty else { throw CLIError(description: "Unknown audit type(s): \(unknown.joined(separator: ", "))") }
            config.appleAuditTypes = list
        }
        if args.flag("--no-custom-rules") { config.runCustomRules = false }
        if args.flag("--no-dark") { config.checkDarkMode = false }
        if args.flag("--no-large-text") { config.checkLargeText = false }
        var language = ReportLanguage.current
        if let v = try args.value("--lang") {
            guard let l = ReportLanguage(rawValue: v) else { throw CLIError(description: "--lang must be en or ko") }
            language = l
        }
        config.launchArguments = try args.values("--launch-arg")
        for kv in try args.values("--launch-env") {
            let parts = kv.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { throw CLIError(description: "--launch-env expects KEY=VALUE, got \(kv)") }
            config.launchEnvironment[parts[0]] = parts[1]
        }

        // Tool / output
        let device = try args.value("--device")
        let failOn = try args.value("--fail-on") ?? "never"
        let threshold: Severity? = failOn == "never" ? nil : Severity(rawValue: failOn)
        if failOn != "never" && threshold == nil { throw CLIError(description: "--fail-on must be critical|warning|info|never") }
        let embed = args.flag("--embed-screenshots")
        let quiet = args.flag("--quiet")
        let verbose = args.flag("--verbose")
        let rebuild = args.flag("--rebuild-runner")
        let noSigning = args.flag("--no-signing")

        let toolRoot: URL
        if let root = try args.value("--tool-root") {
            toolRoot = resolvePath(root)
        } else if let env = ProcessInfo.processInfo.environment["A11Y_AUDITOR_ROOT"] {
            toolRoot = resolvePath(env)
        } else if let found = AuditPaths.locateToolRoot(startingAt: [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
            URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent(),
        ]) {
            toolRoot = found
        } else {
            throw CLIError(description: "Could not find the A11yAuditor repo. Pass --tool-root or set A11Y_AUDITOR_ROOT.")
        }

        let hint: String
        switch source {
        case let .project(_, scheme, _, _): hint = scheme
        case let .prebuilt(url): hint = url.deletingPathExtension().lastPathComponent
        case let .installed(id): hint = id
        }
        let outDir = try args.value("--out").map(resolvePath)
            ?? AuditPaths.newRunDirectory(in: resolvePath("a11y-report"), bundleHint: hint)

        guard args.leftovers.isEmpty else {
            throw CLIError(description: "Unknown argument(s): \(args.leftovers.joined(separator: " "))\n\nRun with --help.")
        }

        // Resolve --device by name or UDID.
        var udid: String?
        if let device {
            let sims = try await SimulatorService.available()
            guard let match = sims.first(where: { $0.udid == device || $0.name == device })
                ?? sims.first(where: { $0.name.localizedCaseInsensitiveContains(device) }) else {
                throw CLIError(description: "No iOS 17+ simulator matching \"\(device)\". Try --list-devices.")
            }
            udid = match.udid
        }

        let options = AuditOptions(
            appSource: source, simulatorUDID: udid, crawler: config, outputDirectory: outDir,
            toolRoot: toolRoot, rebuildRunner: rebuild, disableCodeSigning: noSigning,
            language: language
        )

        let outcome = try await AuditSession.run(options) { event in
            switch event {
            case let .step(s): print("▶︎ \(s)")
            case let .crawler(s): print("  \(s)")
            case let .log(s):
                if verbose { print("    \(s)") }
                else if !quiet, s.contains("error:") || s.contains("** BUILD FAILED") || s.contains("** TEST") { print("    \(s)") }
            }
        }

        if embed {
            let html = HTMLReportRenderer(embedScreenshotsFrom: outcome.directory, language: language).render(outcome.report)
            try html.write(to: outcome.html, atomically: true, encoding: .utf8)
        }
        printSummary(outcome)

        if let threshold, outcome.report.hasIssues(atLeast: threshold) {
            eprint("Failing: found issues at or above \(threshold.rawValue).")
            return 2
        }
        return 0
    } catch {
        eprint("error: \((error as? LocalizedError)?.errorDescription ?? String(describing: error))")
        return 1
    }
}

exit(await runCLI())
