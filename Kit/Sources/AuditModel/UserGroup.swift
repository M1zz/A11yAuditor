import Foundation

/// Who an audit is for. The UI asks about people, not about XCUIAccessibilityAuditType names;
/// each group maps to the checks that catch the problems that group runs into.
public enum UserGroup: String, Codable, CaseIterable, Hashable, Sendable {
    /// Can't see the screen and listens with VoiceOver.
    case blind = "blind"
    /// Has trouble reading small or faint text (low vision, presbyopia, large text users).
    case lowVision = "low-vision"
    /// Has trouble telling colours apart (colour blindness).
    case colorVision = "color-vision"
    /// Has trouble hitting small targets (tremor, limited dexterity, one-handed use).
    case motor = "motor"

    /// Apple `performAccessibilityAudit` types this group needs.
    public var appleAuditTypes: [String] {
        switch self {
        case .blind: return ["sufficientElementDescription", "elementDetection", "trait"]
        case .lowVision: return ["contrast", "dynamicType", "textClipped"]
        case .colorVision: return ["contrast"]
        case .motor: return ["hitRegion"]
        }
    }

    public var usesLabelRules: Bool { self == .blind }
    public var usesTouchTargetRules: Bool { self == .motor }
}

extension CrawlerConfig {
    /// Turn on exactly the checks the given groups need (in a stable order).
    public mutating func apply(groups: Set<UserGroup>) {
        let wanted = Set(groups.flatMap(\.appleAuditTypes))
        appleAuditTypes = CrawlerConfig.allAppleAuditTypes.filter(wanted.contains)
        checkLabels = groups.contains { $0.usesLabelRules }
        checkTouchTargets = groups.contains { $0.usesTouchTargetRules }
        runCustomRules = checkLabels || checkTouchTargets
        // Dark Mode re-runs contrast; the large-text pass re-runs clipped text.
        checkDarkMode = wanted.contains("contrast")
        checkLargeText = wanted.contains("textClipped")
    }
}
