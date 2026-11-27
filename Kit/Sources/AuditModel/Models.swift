import Foundation

public enum AuditSchema {
    public static let version = 1
}

// MARK: - Geometry

public struct AuditRect: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let zero = AuditRect(x: 0, y: 0, width: 0, height: 0)

    public var isEmpty: Bool { width <= 0 || height <= 0 }
    public var area: Double { max(0, width) * max(0, height) }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    public func intersects(_ other: AuditRect) -> Bool {
        intersectionArea(other) > 0
    }

    public func intersectionArea(_ other: AuditRect) -> Double {
        let ix = max(0, min(x + width, other.x + other.width) - max(x, other.x))
        let iy = max(0, min(y + height, other.y + other.height) - max(y, other.y))
        return ix * iy
    }

    /// Intersection-over-union, used to decide whether two findings point at the same element.
    public func iou(_ other: AuditRect) -> Double {
        let inter = intersectionArea(other)
        let union = area + other.area - inter
        return union > 0 ? inter / union : 0
    }
}

public struct AuditSize: Codable, Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

// MARK: - Classification

public enum Severity: String, Codable, CaseIterable, Sendable, Identifiable {
    case critical
    case warning
    case info

    public var id: String { rawValue }

    /// Lower = more severe. Use for sorting.
    public var rank: Int {
        switch self {
        case .critical: return 0
        case .warning: return 1
        case .info: return 2
        }
    }

    /// True when `self` is at least as severe as `threshold`.
    public func isAtLeast(_ threshold: Severity) -> Bool { rank <= threshold.rank }

    public var displayName: String {
        switch self {
        case .critical: return "Critical"
        case .warning: return "Warning"
        case .info: return "Info"
        }
    }
}

public enum IssueSource: String, Codable, Sendable {
    /// XCUIApplication.performAccessibilityAudit (Xcode 15+).
    case apple
    /// A11y Auditor's own rules (AccessibilityRules).
    case custom
}

public enum IssueCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case contrast
    case hitRegion
    case elementDescription
    case missingLabel
    case poorLabel
    case redundantTrait
    case ambiguousLabel
    case dynamicType
    case textClipped
    case trait
    case elementDetection
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .contrast: return "Color contrast"
        case .hitRegion: return "Touch target too small"
        case .elementDescription: return "Insufficient element description"
        case .missingLabel: return "Missing VoiceOver label"
        case .poorLabel: return "Non-human-readable label"
        case .redundantTrait: return "Label repeats the trait"
        case .ambiguousLabel: return "Ambiguous duplicate labels"
        case .dynamicType: return "Dynamic Type not supported"
        case .textClipped: return "Clipped text"
        case .trait: return "Incorrect trait"
        case .elementDetection: return "Element not detectable"
        case .other: return "Other"
        }
    }

    public var defaultSeverity: Severity {
        switch self {
        case .contrast, .elementDescription, .missingLabel: return .critical
        case .hitRegion, .poorLabel, .dynamicType, .textClipped, .elementDetection: return .warning
        case .redundantTrait, .ambiguousLabel, .trait, .other: return .info
        }
    }

    /// The guideline this category maps to.
    public var guideline: String {
        switch self {
        case .contrast: return "WCAG 1.4.3 Contrast (Minimum)"
        case .hitRegion: return "WCAG 2.5.8 Target Size · Apple HIG 44×44 pt"
        case .elementDescription, .missingLabel: return "WCAG 1.1.1 / 4.1.2 Name, Role, Value"
        case .poorLabel: return "WCAG 2.4.6 Headings and Labels"
        case .redundantTrait: return "Apple HIG · VoiceOver labels"
        case .ambiguousLabel: return "WCAG 2.4.4 Link Purpose (In Context)"
        case .dynamicType: return "WCAG 1.4.4 Resize Text"
        case .textClipped: return "WCAG 1.4.4 / 1.4.10 Reflow"
        case .trait: return "WCAG 4.1.2 Name, Role, Value"
        case .elementDetection: return "WCAG 4.1.2 Name, Role, Value"
        case .other: return "—"
        }
    }

    public var remediation: String {
        switch self {
        case .contrast:
            return "Text needs at least 4.5:1 contrast (3:1 for large text). Check Light, Dark and Increase Contrast modes."
        case .hitRegion:
            return "Make the tappable area at least 44×44 pt — e.g. .frame(minWidth: 44, minHeight: 44) + .contentShape(Rectangle()), or larger UIButton.Configuration contentInsets."
        case .elementDescription, .missingLabel:
            return "Give the control a short label that states its purpose: .accessibilityLabel(\"Close\") / accessibilityLabel = \"Close\"."
        case .poorLabel:
            return "The label looks like an asset/symbol/identifier name. Replace it with words a person would say (\"ic_close\" → \"Close\")."
        case .redundantTrait:
            return "VoiceOver already announces the role. Drop words like \"button\" / \"버튼\" from the label."
        case .ambiguousLabel:
            return "Several controls share one label. Make each unique (\"Edit profile\", \"Edit address\") or add .accessibilityHint."
        case .dynamicType:
            return "Use text styles (.font(.body), UIFont.preferredFont) and adjustsFontForContentSizeCategory = true."
        case .textClipped:
            return "Allow text to wrap (lineLimit(nil) / numberOfLines = 0) and avoid fixed heights on text containers."
        case .trait:
            return "Set the correct traits (.isButton, .isHeader, .isSelected) so VoiceOver announces the right role/state."
        case .elementDetection:
            return "Expose the element to accessibility (isAccessibilityElement / .accessibilityElement(children:))."
        case .other:
            return "See the detailed description."
        }
    }
}

// MARK: - Findings

public struct ElementInfo: Codable, Hashable, Sendable {
    public var type: String
    public var label: String
    public var identifier: String
    public var value: String?
    public var frame: AuditRect

    public init(type: String, label: String, identifier: String, value: String? = nil, frame: AuditRect) {
        self.type = type
        self.label = label
        self.identifier = identifier
        self.value = value
        self.frame = frame
    }

    /// Short human-readable reference, e.g. `button "Close" #closeButton`.
    public var displayName: String {
        var parts = [type]
        if !label.isEmpty { parts.append("\"\(label)\"") }
        if !identifier.isEmpty { parts.append("#\(identifier)") }
        return parts.joined(separator: " ")
    }
}

public struct AuditIssue: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var source: IssueSource
    public var category: IssueCategory
    public var severity: Severity
    public var message: String
    public var detail: String?
    public var element: ElementInfo?

    public init(
        id: String = UUID().uuidString,
        source: IssueSource,
        category: IssueCategory,
        severity: Severity? = nil,
        message: String,
        detail: String? = nil,
        element: ElementInfo? = nil
    ) {
        self.id = id
        self.source = source
        self.category = category
        self.severity = severity ?? category.defaultSeverity
        self.message = message
        self.detail = detail
        self.element = element
    }

    /// Stable key used to group the same problem across screens (frame excluded on purpose).
    public var groupKey: String {
        let el = element.map { "\($0.type)|\($0.identifier)|\($0.label)" } ?? message
        return "\(category.rawValue)|\(el)"
    }
}

public struct ScreenResult: Codable, Hashable, Identifiable, Sendable {
    public var index: Int
    public var title: String
    /// Human-readable steps from launch to this screen.
    public var path: [String]
    public var screenSize: AuditSize
    /// Relative to the report directory.
    public var screenshotFile: String?
    public var elementCount: Int
    public var issues: [AuditIssue]
    public var auditErrors: [String]

    public var id: Int { index }

    public init(
        index: Int,
        title: String,
        path: [String],
        screenSize: AuditSize,
        screenshotFile: String?,
        elementCount: Int,
        issues: [AuditIssue],
        auditErrors: [String] = []
    ) {
        self.index = index
        self.title = title
        self.path = path
        self.screenSize = screenSize
        self.screenshotFile = screenshotFile
        self.elementCount = elementCount
        self.issues = issues
        self.auditErrors = auditErrors
    }

    public func count(_ severity: Severity) -> Int { issues.filter { $0.severity == severity }.count }
}

public struct CrawlStats: Codable, Hashable, Sendable {
    public var actionsTaken: Int
    public var relaunches: Int
    public var durationSeconds: Double
    public var stopReason: String

    public init(actionsTaken: Int = 0, relaunches: Int = 0, durationSeconds: Double = 0, stopReason: String = "running") {
        self.actionsTaken = actionsTaken
        self.relaunches = relaunches
        self.durationSeconds = durationSeconds
        self.stopReason = stopReason
    }
}

public struct IssueGroup: Hashable, Identifiable, Sendable {
    public var key: String
    public var representative: AuditIssue
    public var screenIndices: [Int]

    public var id: String { key }
    public var occurrences: Int { screenIndices.count }
}

public struct AuditReport: Codable, Hashable, Sendable {
    public var schemaVersion: Int
    public var bundleID: String
    public var deviceName: String?
    public var osVersion: String?
    public var startedAt: Date
    public var finishedAt: Date?
    public var screens: [ScreenResult]
    public var notes: [String]
    public var stats: CrawlStats

    public init(
        bundleID: String,
        deviceName: String? = nil,
        osVersion: String? = nil,
        startedAt: Date = Date(),
        finishedAt: Date? = nil,
        screens: [ScreenResult] = [],
        notes: [String] = [],
        stats: CrawlStats = CrawlStats()
    ) {
        self.schemaVersion = AuditSchema.version
        self.bundleID = bundleID
        self.deviceName = deviceName
        self.osVersion = osVersion
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.screens = screens
        self.notes = notes
        self.stats = stats
    }

    public var allIssues: [AuditIssue] { screens.flatMap(\.issues) }

    public func count(_ severity: Severity) -> Int { allIssues.filter { $0.severity == severity }.count }

    public var countsByCategory: [(category: IssueCategory, count: Int)] {
        let grouped = Dictionary(grouping: allIssues, by: \.category)
        return IssueCategory.allCases
            .compactMap { cat in grouped[cat].map { (cat, $0.count) } }
            .sorted { $0.count > $1.count }
    }

    /// The same finding on several screens (e.g. a shared tab bar) collapses into one group.
    public var groupedIssues: [IssueGroup] {
        var order: [String] = []
        var groups: [String: IssueGroup] = [:]
        for screen in screens {
            for issue in screen.issues {
                let key = issue.groupKey
                if var g = groups[key] {
                    if !g.screenIndices.contains(screen.index) { g.screenIndices.append(screen.index) }
                    groups[key] = g
                } else {
                    groups[key] = IssueGroup(key: key, representative: issue, screenIndices: [screen.index])
                    order.append(key)
                }
            }
        }
        return order.compactMap { groups[$0] }.sorted {
            if $0.representative.severity.rank != $1.representative.severity.rank {
                return $0.representative.severity.rank < $1.representative.severity.rank
            }
            return $0.occurrences > $1.occurrences
        }
    }

    /// Returns true when there is at least one issue at or above `threshold`.
    public func hasIssues(atLeast threshold: Severity) -> Bool {
        allIssues.contains { $0.severity.isAtLeast(threshold) }
    }
}

// MARK: - JSON

public enum AuditJSON {
    public static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    public static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public static func loadReport(from url: URL) throws -> AuditReport {
        try decoder.decode(AuditReport.self, from: Data(contentsOf: url))
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
