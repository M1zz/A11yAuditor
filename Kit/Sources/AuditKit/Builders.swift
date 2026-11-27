import Foundation

public enum BuildError: Error, LocalizedError {
    case noAppProduct(scheme: String)
    case missingInfoPlist(URL)
    case missingBundleID(URL)
    case xcodegenMissing
    case runnerProjectNotFound(URL)
    case xctestrunNotFound(URL)

    public var errorDescription: String? {
        switch self {
        case let .noAppProduct(scheme):
            return "Scheme \"\(scheme)\" does not build an iOS .app product."
        case let .missingInfoPlist(url):
            return "No Info.plist inside \(url.path)."
        case let .missingBundleID(url):
            return "CFBundleIdentifier missing in \(url.lastPathComponent)."
        case .xcodegenMissing:
            return "XcodeGen is required to generate the runner project. Install it with `brew install xcodegen`."
        case let .runnerProjectNotFound(url):
            return "Runner project spec not found at \(url.path). Point the tool root at the A11yAuditor repository."
        case let .xctestrunNotFound(url):
            return "build-for-testing finished but no .xctestrun was found under \(url.path)."
        }
    }
}

public struct BuiltApp: Sendable {
    public var url: URL
    public var bundleID: String
}

// MARK: - Target app

public enum AppBuilder {
    public static func build(
        project: URL,
        isWorkspace: Bool,
        scheme: String,
        configuration: String,
        simulator: Simulator,
        derivedData: URL,
        disableCodeSigning: Bool,
        onLine: (@Sendable (String) -> Void)?
    ) async throws -> BuiltApp {
        let base = [
            isWorkspace ? "-workspace" : "-project", project.path,
            "-scheme", scheme,
            "-configuration", configuration,
            "-sdk", "iphonesimulator",
            "-destination", "id=\(simulator.udid)",
            "-derivedDataPath", derivedData.path,
        ]
        var buildArgs = base + ["build", "ONLY_ACTIVE_ARCH=YES"]
        if disableCodeSigning { buildArgs.append("CODE_SIGNING_ALLOWED=NO") }
        try await Shell.run("xcodebuild", buildArgs, onLine: onLine)

        let settings = try await Shell.run("xcodebuild", base + ["-showBuildSettings", "-json"], mergeStderr: false)
        guard let url = appProductURL(fromBuildSettingsJSON: Data(settings.output.utf8)) else {
            throw BuildError.noAppProduct(scheme: scheme)
        }
        return BuiltApp(url: url, bundleID: try bundleIdentifier(of: url))
    }

    /// Picks the first target whose product is an `.app` (skips extensions, frameworks, test bundles).
    public static func appProductURL(fromBuildSettingsJSON data: Data) -> URL? {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        for entry in entries {
            guard let s = entry["buildSettings"] as? [String: Any],
                  (s["WRAPPER_EXTENSION"] as? String) == "app",
                  let dir = s["TARGET_BUILD_DIR"] as? String,
                  let name = s["FULL_PRODUCT_NAME"] as? String
            else { continue }
            if let type = s["PRODUCT_TYPE"] as? String, type.contains("watchapp") { continue }
            return URL(fileURLWithPath: dir).appendingPathComponent(name)
        }
        return nil
    }

    public static func bundleIdentifier(of appURL: URL) throws -> String {
        let plistURL = appURL.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plistURL) else { throw BuildError.missingInfoPlist(appURL) }
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let id = plist?["CFBundleIdentifier"] as? String, !id.isEmpty else {
            throw BuildError.missingBundleID(appURL)
        }
        return id
    }

    /// `xcodebuild -list -json` → scheme names.
    public static func listSchemes(project: URL, isWorkspace: Bool) async throws -> [String] {
        let r = try await Shell.run("xcodebuild", ["-list", "-json", isWorkspace ? "-workspace" : "-project", project.path], mergeStderr: false)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(r.output.utf8)) as? [String: Any] else { return [] }
        let container = (obj["workspace"] ?? obj["project"]) as? [String: Any]
        return (container?["schemes"] as? [String]) ?? []
    }
}

// MARK: - Runner (UI-test bundle that does the crawling)

public enum RunnerBuilder {
    public static let projectName = "A11yAuditor.xcodeproj"
    public static let scheme = "AuditRunner"
    public static let testIdentifier = "AuditRunnerUITests/AccessibilityCrawlTests/testCrawlAndAudit"

    /// Generates A11yAuditor.xcodeproj with XcodeGen when missing or older than project.yml.
    public static func ensureProject(toolRoot: URL, onLine: (@Sendable (String) -> Void)?) async throws -> URL {
        let spec = toolRoot.appendingPathComponent("project.yml")
        let project = toolRoot.appendingPathComponent(projectName)
        guard FileManager.default.fileExists(atPath: spec.path) else { throw BuildError.runnerProjectNotFound(spec) }

        let projectDate = modificationDate(of: project.appendingPathComponent("project.pbxproj"))
        if let projectDate, let specDate = modificationDate(of: spec), projectDate >= specDate {
            return project
        }
        guard await Shell.which("xcodegen") else { throw BuildError.xcodegenMissing }
        onLine?("Generating \(projectName) with XcodeGen…")
        try await Shell.run("xcodegen", ["generate", "--spec", spec.path], currentDirectory: toolRoot, onLine: onLine)
        return project
    }

    /// Builds the runner once and reuses the .xctestrun until runner sources change.
    public static func buildForTesting(
        toolRoot: URL,
        simulator: Simulator,
        derivedData: URL,
        force: Bool,
        onLine: (@Sendable (String) -> Void)?
    ) async throws -> URL {
        let products = derivedData.appendingPathComponent("Build/Products")
        if !force, let existing = findXCTestRun(in: products),
           let builtAt = modificationDate(of: existing),
           let sourcesAt = newestModification(in: [
               toolRoot.appendingPathComponent("Runner"),
               toolRoot.appendingPathComponent("Kit/Sources/AuditModel"),
               toolRoot.appendingPathComponent("project.yml"),
           ]),
           builtAt >= sourcesAt {
            onLine?("Reusing cached runner build.")
            return existing
        }

        let project = try await ensureProject(toolRoot: toolRoot, onLine: onLine)
        try await Shell.run("xcodebuild", [
            "build-for-testing",
            "-project", project.path,
            "-scheme", scheme,
            "-destination", "id=\(simulator.udid)",
            "-derivedDataPath", derivedData.path,
        ], onLine: onLine)

        guard let run = findXCTestRun(in: products) else { throw BuildError.xctestrunNotFound(products) }
        return run
    }

    static func findXCTestRun(in dir: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return items
            .filter { $0.pathExtension == "xctestrun" && $0.lastPathComponent.contains("iphonesimulator") }
            .max { (modificationDate(of: $0) ?? .distantPast) < (modificationDate(of: $1) ?? .distantPast) }
    }

    /// Writes a copy of the .xctestrun with env vars injected into every test target.
    /// Belt-and-braces next to TEST_RUNNER_* passthrough; handles format v1 and v2.
    public static func injectEnvironment(_ vars: [String: String], into xctestrun: URL, writingTo dest: URL) throws {
        let data = try Data(contentsOf: xctestrun)
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard let root = try PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: &format) as? NSMutableDictionary else {
            try data.write(to: dest)
            return
        }
        inject(vars, in: root)
        let out = try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
        try out.write(to: dest, options: .atomic)
    }

    static func inject(_ vars: [String: String], in node: Any) {
        if let dict = node as? NSMutableDictionary {
            if dict["TestBundlePath"] != nil {
                for key in ["TestingEnvironmentVariables", "EnvironmentVariables"] {
                    let existing = (dict[key] as? NSMutableDictionary) ?? NSMutableDictionary()
                    for (k, v) in vars { existing[k] = v }
                    dict[key] = existing
                }
            }
            for value in dict.allValues { inject(vars, in: value) }
        } else if let array = node as? NSArray {
            for value in array { inject(vars, in: value) }
        }
    }
}

// MARK: - File dates

func modificationDate(of url: URL) -> Date? {
    (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
}

func newestModification(in urls: [URL]) -> Date? {
    var newest: Date?
    let fm = FileManager.default
    for url in urls {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
        if !isDir.boolValue {
            if let d = modificationDate(of: url), d > (newest ?? .distantPast) { newest = d }
            continue
        }
        let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.contentModificationDateKey])
        while let file = enumerator?.nextObject() as? URL {
            if let d = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               d > (newest ?? .distantPast) {
                newest = d
            }
        }
    }
    return newest
}
