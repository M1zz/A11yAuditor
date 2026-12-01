import Foundation

public enum AlertPolicy: String, Codable, CaseIterable, Sendable {
    /// Tap "Allow"/"허용" on system permission alerts so more of the app is reachable.
    case allow
    /// Tap "Don't Allow"/"허용 안 함".
    case deny
}

/// Everything the on-device crawler needs. Written to JSON by the Mac side, read by the UI-test runner.
public struct CrawlerConfig: Codable, Hashable, Sendable {
    /// Env var (inside the test runner) pointing at the config JSON. Set from the host as `TEST_RUNNER_A11Y_CONFIG_PATH`.
    public static let environmentKey = "A11Y_CONFIG_PATH"
    /// Last-resort location the runner checks when the env var did not arrive.
    public static let fallbackPath = "/tmp/a11y-auditor/current-config.json"

    public static let allAppleAuditTypes = [
        "contrast", "elementDetection", "hitRegion", "sufficientElementDescription",
        "dynamicType", "textClipped", "trait",
    ]

    public static let defaultDenyKeywords = [
        "delete", "remove", "log out", "logout", "sign out", "purchase", "buy", "subscribe",
        "pay", "reset", "erase", "report", "block", "call",
        "삭제", "제거", "로그아웃", "탈퇴", "구매", "결제", "구독", "초기화", "신고", "차단", "전화",
    ]

    public var bundleID: String
    public var outputDirectory: String
    public var deviceName: String?
    public var osVersion: String?

    public var maxScreens: Int
    public var maxDepth: Int
    public var maxActionsPerScreen: Int
    /// Cells in long lists usually lead to the same template; only try the first N.
    public var maxCellsPerScreen: Int
    public var timeBudgetSeconds: Double
    public var settleDelay: Double
    /// Jaccard similarity at/above which two captures count as the same screen.
    public var sameScreenThreshold: Double

    public var minTouchTarget: Double
    public var appleAuditTypes: [String]
    public var runCustomRules: Bool
    /// Custom rules: missing/poor/duplicate labels (VoiceOver users).
    public var checkLabels: Bool
    /// Custom rule: touch targets smaller than `minTouchTarget`.
    public var checkTouchTargets: Bool
    /// Switch each screen to Dark Mode and run the contrast audit again.
    public var checkDarkMode: Bool
    /// After the crawl, relaunch at the largest accessibility text size and look for clipped text.
    public var checkLargeText: Bool
    public var largeTextMaxScreens: Int
    /// Extra time allowed for the large-text pass, on top of `timeBudgetSeconds`.
    public var largeTextSeconds: Double

    public var denyKeywords: [String]
    public var alertPolicy: AlertPolicy
    public var launchArguments: [String]
    public var launchEnvironment: [String: String]

    public init(
        bundleID: String = "",
        outputDirectory: String = "",
        deviceName: String? = nil,
        osVersion: String? = nil,
        maxScreens: Int = 30,
        maxDepth: Int = 6,
        maxActionsPerScreen: Int = 25,
        maxCellsPerScreen: Int = 3,
        timeBudgetSeconds: Double = 600,
        settleDelay: Double = 0.8,
        sameScreenThreshold: Double = 0.75,
        minTouchTarget: Double = 44,
        appleAuditTypes: [String] = CrawlerConfig.allAppleAuditTypes,
        runCustomRules: Bool = true,
        checkLabels: Bool = true,
        checkTouchTargets: Bool = true,
        checkDarkMode: Bool = true,
        checkLargeText: Bool = true,
        largeTextMaxScreens: Int = 8,
        largeTextSeconds: Double = 180,
        denyKeywords: [String] = CrawlerConfig.defaultDenyKeywords,
        alertPolicy: AlertPolicy = .allow,
        launchArguments: [String] = [],
        launchEnvironment: [String: String] = [:]
    ) {
        self.bundleID = bundleID
        self.outputDirectory = outputDirectory
        self.deviceName = deviceName
        self.osVersion = osVersion
        self.maxScreens = maxScreens
        self.maxDepth = maxDepth
        self.maxActionsPerScreen = maxActionsPerScreen
        self.maxCellsPerScreen = maxCellsPerScreen
        self.timeBudgetSeconds = timeBudgetSeconds
        self.settleDelay = settleDelay
        self.sameScreenThreshold = sameScreenThreshold
        self.minTouchTarget = minTouchTarget
        self.appleAuditTypes = appleAuditTypes
        self.runCustomRules = runCustomRules
        self.checkLabels = checkLabels
        self.checkTouchTargets = checkTouchTargets
        self.checkDarkMode = checkDarkMode
        self.checkLargeText = checkLargeText
        self.largeTextMaxScreens = largeTextMaxScreens
        self.largeTextSeconds = largeTextSeconds
        self.denyKeywords = denyKeywords
        self.alertPolicy = alertPolicy
        self.launchArguments = launchArguments
        self.launchEnvironment = launchEnvironment
    }

    // Tolerant decoding: any missing key falls back to its default, so hand-written configs stay short.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CrawlerConfig()
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID) ?? d.bundleID
        outputDirectory = try c.decodeIfPresent(String.self, forKey: .outputDirectory) ?? d.outputDirectory
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName)
        osVersion = try c.decodeIfPresent(String.self, forKey: .osVersion)
        maxScreens = try c.decodeIfPresent(Int.self, forKey: .maxScreens) ?? d.maxScreens
        maxDepth = try c.decodeIfPresent(Int.self, forKey: .maxDepth) ?? d.maxDepth
        maxActionsPerScreen = try c.decodeIfPresent(Int.self, forKey: .maxActionsPerScreen) ?? d.maxActionsPerScreen
        maxCellsPerScreen = try c.decodeIfPresent(Int.self, forKey: .maxCellsPerScreen) ?? d.maxCellsPerScreen
        timeBudgetSeconds = try c.decodeIfPresent(Double.self, forKey: .timeBudgetSeconds) ?? d.timeBudgetSeconds
        settleDelay = try c.decodeIfPresent(Double.self, forKey: .settleDelay) ?? d.settleDelay
        sameScreenThreshold = try c.decodeIfPresent(Double.self, forKey: .sameScreenThreshold) ?? d.sameScreenThreshold
        minTouchTarget = try c.decodeIfPresent(Double.self, forKey: .minTouchTarget) ?? d.minTouchTarget
        appleAuditTypes = try c.decodeIfPresent([String].self, forKey: .appleAuditTypes) ?? d.appleAuditTypes
        runCustomRules = try c.decodeIfPresent(Bool.self, forKey: .runCustomRules) ?? d.runCustomRules
        checkLabels = try c.decodeIfPresent(Bool.self, forKey: .checkLabels) ?? d.checkLabels
        checkTouchTargets = try c.decodeIfPresent(Bool.self, forKey: .checkTouchTargets) ?? d.checkTouchTargets
        checkDarkMode = try c.decodeIfPresent(Bool.self, forKey: .checkDarkMode) ?? d.checkDarkMode
        checkLargeText = try c.decodeIfPresent(Bool.self, forKey: .checkLargeText) ?? d.checkLargeText
        largeTextMaxScreens = try c.decodeIfPresent(Int.self, forKey: .largeTextMaxScreens) ?? d.largeTextMaxScreens
        largeTextSeconds = try c.decodeIfPresent(Double.self, forKey: .largeTextSeconds) ?? d.largeTextSeconds
        denyKeywords = try c.decodeIfPresent([String].self, forKey: .denyKeywords) ?? d.denyKeywords
        alertPolicy = try c.decodeIfPresent(AlertPolicy.self, forKey: .alertPolicy) ?? d.alertPolicy
        launchArguments = try c.decodeIfPresent([String].self, forKey: .launchArguments) ?? d.launchArguments
        launchEnvironment = try c.decodeIfPresent([String: String].self, forKey: .launchEnvironment) ?? d.launchEnvironment
    }

    /// True if tapping an element with this label/identifier could do something destructive or costly.
    public func isDenied(label: String, identifier: String) -> Bool {
        let haystack = (label + " " + identifier).lowercased()
        return denyKeywords.contains { kw in
            let k = kw.trimmingCharacters(in: .whitespaces).lowercased()
            return !k.isEmpty && haystack.contains(k)
        }
    }
}

/// The runner can't change the simulator's appearance by itself (XCUIDevice.appearance has no visible effect
/// on recent simulators), so it asks the Mac side: it writes the wanted appearance into this file in the
/// output directory, the Mac side runs `simctl ui … appearance` and deletes the file as the acknowledgement.
public enum AppearanceRequest {
    public static let fileName = "appearance-request.txt"
}

/// Names recorded in `AuditReport.checksRun`, so the checklist can tell "passed" from "never looked".
public enum CheckName {
    public static let labels = "labels"
    public static let focusOrder = "focusOrder"
    public static let images = "images"
    public static let touchTargets = "touchTargets"
    public static let dark = "dark"
    public static let largeText = "largeText"
}

extension CrawlerConfig {
    /// Every check this configuration switches on: Apple audit type names plus `CheckName`s.
    public var checkNames: [String] {
        var names = appleAuditTypes
        if runCustomRules && checkLabels { names += [CheckName.labels, CheckName.focusOrder, CheckName.images] }
        if runCustomRules && checkTouchTargets { names.append(CheckName.touchTargets) }
        if checkDarkMode && appleAuditTypes.contains("contrast") { names.append(CheckName.dark) }
        if checkLargeText && appleAuditTypes.contains("textClipped") { names.append(CheckName.largeText) }
        return names
    }
}
