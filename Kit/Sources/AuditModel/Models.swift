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

    public func displayName(_ language: ReportLanguage) -> String {
        guard language == .ko else { return displayName }
        switch self {
        case .critical: return "심각"
        case .warning: return "주의"
        case .info: return "참고"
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
    /// Elements whose accessibility order runs against the visual top-to-bottom order.
    case focusOrder
    /// Images exposed to VoiceOver under a file or symbol name.
    case decorativeImage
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
        case .focusOrder: return "Reading order looks out of sequence"
        case .decorativeImage: return "Image exposes a file or symbol name"
        case .other: return "Other"
        }
    }

    public func displayName(_ language: ReportLanguage) -> String {
        guard language == .ko else { return displayName }
        switch self {
        case .contrast: return "색 대비 부족"
        case .hitRegion: return "터치 영역이 작음"
        case .elementDescription: return "요소 설명 부족"
        case .missingLabel: return "보이스오버 라벨 없음"
        case .poorLabel: return "사람 말이 아닌 라벨"
        case .redundantTrait: return "라벨에 역할 이름이 중복"
        case .ambiguousLabel: return "같은 라벨이 여러 개"
        case .dynamicType: return "글자 크기 조절 미지원"
        case .textClipped: return "글자 잘림"
        case .trait: return "역할(특성)이 맞지 않음"
        case .elementDetection: return "보조 기술이 찾지 못하는 요소"
        case .focusOrder: return "읽는 순서가 어긋나 보임"
        case .decorativeImage: return "이미지가 파일·심볼 이름으로 읽힘"
        case .other: return "기타"
        }
    }

    public var defaultSeverity: Severity {
        switch self {
        case .contrast, .elementDescription, .missingLabel: return .critical
        case .hitRegion, .poorLabel, .dynamicType, .textClipped, .elementDetection, .decorativeImage: return .warning
        case .redundantTrait, .ambiguousLabel, .trait, .focusOrder, .other: return .info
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
        case .focusOrder: return "WCAG 1.3.2 Meaningful Sequence · 2.4.3 Focus Order"
        case .decorativeImage: return "WCAG 1.1.1 Non-text Content"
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
        case .focusOrder:
            return "Swipe through the screen with VoiceOver. If the order is wrong, set .accessibilitySortPriority or accessibilityElements, or group the related views."
        case .decorativeImage:
            return "If the image is decoration, hide it (Image(decorative:) / .accessibilityHidden(true)). If it carries meaning, give it a label in words."
        case .other:
            return "See the detailed description."
        }
    }

    public func remediation(_ language: ReportLanguage) -> String {
        guard language == .ko else { return remediation }
        switch self {
        case .contrast:
            return "글자는 배경과 4.5:1 이상(큰 글자는 3:1) 대비가 필요해요. 라이트, 다크, 대비 증가 모드에서 모두 확인하세요."
        case .hitRegion:
            return "누를 수 있는 영역을 44×44 pt 이상으로 만드세요. 예: .frame(minWidth: 44, minHeight: 44) + .contentShape(Rectangle())."
        case .elementDescription, .missingLabel:
            return "무엇을 하는 컨트롤인지 짧은 라벨을 주세요. 예: .accessibilityLabel(\"닫기\")."
        case .poorLabel:
            return "라벨이 에셋, 심볼, 코드 이름처럼 보여요. 사람이 말하는 단어로 바꾸세요 (\"ic_close\" → \"닫기\")."
        case .redundantTrait:
            return "보이스오버가 역할을 이미 읽어 줘요. 라벨에서 \"버튼\" 같은 단어를 빼세요."
        case .ambiguousLabel:
            return "여러 컨트롤이 같은 라벨을 써요. 각각 구분되게 바꾸거나(\"프로필 편집\", \"주소 편집\") .accessibilityHint를 붙이세요."
        case .dynamicType:
            return "텍스트 스타일(.font(.body), UIFont.preferredFont)을 쓰고 adjustsFontForContentSizeCategory = true로 두세요."
        case .textClipped:
            return "글자가 줄바꿈되게 하고(lineLimit(nil) / numberOfLines = 0), 글자를 담는 뷰에 고정 높이를 주지 마세요."
        case .trait:
            return "알맞은 특성(.isButton, .isHeader, .isSelected)을 지정해서 보이스오버가 역할과 상태를 바르게 읽게 하세요."
        case .elementDetection:
            return "요소를 접근성에 노출하세요 (isAccessibilityElement / .accessibilityElement(children:))."
        case .focusOrder:
            return "보이스오버로 화면을 쓸어 넘겨 보세요. 순서가 틀리면 .accessibilitySortPriority나 accessibilityElements로 정하거나, 관련 뷰를 묶으세요."
        case .decorativeImage:
            return "장식이면 숨기세요 (Image(decorative:) / .accessibilityHidden(true)). 의미가 있으면 말로 된 라벨을 주세요."
        case .other:
            return "상세 설명을 보세요."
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

/// A condition the screen was audited under, besides the default (Light Mode, default text size).
public enum AuditVariant: String, Codable, CaseIterable, Hashable, Sendable {
    case dark
    case largeText

    public func displayName(_ language: ReportLanguage) -> String {
        switch (self, language) {
        case (.dark, .en): return "Dark Mode"
        case (.dark, .ko): return "다크 모드"
        case (.largeText, .en): return "Largest text size"
        case (.largeText, .ko): return "가장 큰 글자"
        }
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
    /// Set when the finding only shows up under a non-default condition (Dark Mode, largest text size).
    public var variant: AuditVariant?

    public init(
        id: String = UUID().uuidString,
        source: IssueSource,
        category: IssueCategory,
        severity: Severity? = nil,
        message: String,
        detail: String? = nil,
        element: ElementInfo? = nil,
        variant: AuditVariant? = nil
    ) {
        self.id = id
        self.source = source
        self.category = category
        self.severity = severity ?? category.defaultSeverity
        self.message = message
        self.detail = detail
        self.element = element
        self.variant = variant
    }

    /// `groupKey` without the variant: the same element and category under any condition.
    public var groupKeyIgnoringVariant: String {
        let el = element.map { "\($0.type)|\($0.identifier)|\($0.label)" } ?? message
        return "\(category.rawValue)|\(el)"
    }

    /// Stable key used to group the same problem across screens (frame excluded on purpose).
    public var groupKey: String {
        let el = element.map { "\($0.type)|\($0.identifier)|\($0.label)" } ?? message
        return "\(category.rawValue)|\(variant?.rawValue ?? "")|\(el)"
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
    /// Variants this screen was also audited under.
    public var variantsAudited: [AuditVariant]?
    /// Screenshot per variant (key: `AuditVariant.rawValue`), relative to the report directory.
    public var variantScreenshots: [String: String]?

    public var id: Int { index }

    public func wasAudited(_ variant: AuditVariant) -> Bool { variantsAudited?.contains(variant) ?? false }
    public func screenshot(for variant: AuditVariant?) -> String? {
        guard let variant else { return screenshotFile }
        return variantScreenshots?[variant.rawValue]
    }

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
    /// Names of the checks that were switched on for this run (see `CheckName`). Nil in reports made before the checklist existed.
    public var checksRun: [String]?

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
