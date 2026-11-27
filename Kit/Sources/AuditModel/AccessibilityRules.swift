import Foundation

/// Platform-neutral view of one accessibility element, produced by the runner from an XCUIElementSnapshot.
public struct InspectableElement: Hashable, Sendable {
    public enum Role: String, Hashable, Sendable {
        /// Buttons, links, switches, sliders, steppers, segmented controls…
        case control
        /// Text fields, secure fields, search fields.
        case textInput
        case image
        case text
        /// Cells and everything else (labels usually come from children).
        case container
    }

    public var type: String
    public var role: Role
    public var label: String
    public var identifier: String
    public var title: String
    public var placeholder: String
    public var value: String?
    public var frame: AuditRect
    public var isEnabled: Bool
    /// Inside a navigation bar / tab bar / toolbar — the system extends their hit areas.
    public var isInSystemBar: Bool
    public var isInKeyboard: Bool

    public init(
        type: String,
        role: Role,
        label: String = "",
        identifier: String = "",
        title: String = "",
        placeholder: String = "",
        value: String? = nil,
        frame: AuditRect,
        isEnabled: Bool = true,
        isInSystemBar: Bool = false,
        isInKeyboard: Bool = false
    ) {
        self.type = type
        self.role = role
        self.label = label
        self.identifier = identifier
        self.title = title
        self.placeholder = placeholder
        self.value = value
        self.frame = frame
        self.isEnabled = isEnabled
        self.isInSystemBar = isInSystemBar
        self.isInKeyboard = isInKeyboard
    }

    public var info: ElementInfo {
        ElementInfo(type: type, label: label, identifier: identifier, value: value, frame: frame)
    }

    var trimmedLabel: String { label.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// A11y Auditor's own checks, complementing Apple's performAccessibilityAudit.
public struct AccessibilityRules: Sendable {
    public var minTouchTarget: Double
    /// Tolerance for fractional layouts (43.67 pt rows etc.).
    public var tolerance: Double = 0.5

    public init(minTouchTarget: Double = 44) {
        self.minTouchTarget = minTouchTarget
    }

    public func evaluate(_ elements: [InspectableElement]) -> [AuditIssue] {
        let relevant = elements.filter { !$0.isInKeyboard && !$0.frame.isEmpty }
        var issues: [AuditIssue] = []
        for el in relevant {
            issues += checkLabel(el)
            if let t = checkTouchTarget(el) { issues.append(t) }
        }
        issues += checkDuplicates(relevant)
        return issues
    }

    // MARK: Labels

    func checkLabel(_ el: InspectableElement) -> [AuditIssue] {
        let label = el.trimmedLabel
        let title = el.title.trimmingCharacters(in: .whitespacesAndNewlines)

        switch el.role {
        case .control:
            if label.isEmpty && title.isEmpty {
                let idNote = el.identifier.isEmpty ? "" : " (identifier: \(el.identifier))"
                return [AuditIssue(
                    source: .custom, category: .missingLabel,
                    message: "\(el.type.capitalized) has no accessibility label\(idNote). VoiceOver will only say \"\(el.type)\".",
                    element: el.info
                )]
            }
        case .textInput:
            if label.isEmpty && title.isEmpty {
                if el.placeholder.isEmpty {
                    return [AuditIssue(
                        source: .custom, category: .missingLabel,
                        message: "Text field has neither a label nor a placeholder.",
                        element: el.info
                    )]
                }
                return [AuditIssue(
                    source: .custom, category: .missingLabel, severity: .warning,
                    message: "Text field relies on its placeholder (\"\(el.placeholder)\") as a label; it disappears once the user types.",
                    element: el.info
                )]
            }
        case .image, .text, .container:
            break
        }

        guard !label.isEmpty, el.role != .text else { return [] }

        if Self.isMachineLikeLabel(label) {
            return [AuditIssue(
                source: .custom, category: .poorLabel,
                message: "Label \"\(label)\" looks like an asset, SF Symbol or code identifier, not human words.",
                element: el.info
            )]
        }
        if let word = Self.redundantTraitWord(in: label, role: el.role, type: el.type) {
            return [AuditIssue(
                source: .custom, category: .redundantTrait,
                message: "Label \"\(label)\" contains \"\(word)\"; VoiceOver already announces the role, so it is read twice.",
                element: el.info
            )]
        }
        return []
    }

    // MARK: Touch targets

    func checkTouchTarget(_ el: InspectableElement) -> AuditIssue? {
        guard el.role == .control || el.role == .textInput else { return nil }
        guard el.isEnabled, !el.isInSystemBar else { return nil }
        let minSide = minTouchTarget - tolerance
        guard el.frame.width < minSide || el.frame.height < minSide else { return nil }
        let w = Self.format(el.frame.width), h = Self.format(el.frame.height)
        return AuditIssue(
            source: .custom, category: .hitRegion,
            message: "Touch target is \(w)×\(h) pt (minimum \(Self.format(minTouchTarget))×\(Self.format(minTouchTarget)) pt).",
            element: el.info
        )
    }

    // MARK: Duplicates

    func checkDuplicates(_ elements: [InspectableElement]) -> [AuditIssue] {
        let controls = elements.filter { $0.role == .control && !$0.trimmedLabel.isEmpty && !$0.isInSystemBar }
        let grouped = Dictionary(grouping: controls) { $0.trimmedLabel.lowercased() }
        return grouped.values
            .filter { group in
                // Same label, clearly different places on screen.
                guard group.count >= 2, let first = group.first else { return false }
                return group.dropFirst().contains { $0.frame.iou(first.frame) < 0.5 }
            }
            .sorted { ($0.first?.frame.y ?? 0) < ($1.first?.frame.y ?? 0) }
            .compactMap { group in
                guard let first = group.first else { return nil }
                return AuditIssue(
                    source: .custom, category: .ambiguousLabel,
                    message: "\(group.count) controls share the label \"\(first.trimmedLabel)\"; VoiceOver users cannot tell them apart.",
                    element: first.info
                )
            }
    }

    // MARK: Heuristics (internal for tests)

    static let brandExceptions: Set<String> = [
        "iphone", "ipad", "ipod", "icloud", "imessage", "ios", "ipados", "macos", "watchos", "tvos",
        "visionos", "airpods", "airdrop", "airplay", "facetime", "youtube", "ebay", "linkedin", "github",
    ]

    static let bareSymbolNames: Set<String> = [
        "xmark", "ellipsis", "gearshape", "magnifyingglass", "chevron", "multiply", "checkmark",
    ]

    static func isMachineLikeLabel(_ raw: String) -> Bool {
        let label = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, !label.contains(" ") else { return false }
        let lower = label.lowercased()
        if brandExceptions.contains(lower) { return false }
        guard lower.range(of: "[a-z]", options: .regularExpression) != nil else { return false }

        if bareSymbolNames.contains(lower) { return true }
        // icon.png, close@2x.jpg
        if lower.range(of: #"\.(png|jpe?g|pdf|svg|heic|gif|webp)$"#, options: .regularExpression) != nil { return true }
        // ic_close, btn-back, icon_24
        if lower.range(of: #"^[a-z0-9]+([_-][a-z0-9]+)+$"#, options: .regularExpression) != nil { return true }
        // chevron.left, square.and.arrow.up (SF Symbol names)
        if lower.range(of: #"^[a-z][a-z0-9]*(\.[a-z0-9]+)+$"#, options: .regularExpression) != nil { return true }
        // closeButton, icBack
        if label.range(of: #"^[a-z]+([A-Z][a-z0-9]*)+$"#, options: .regularExpression) != nil { return true }
        // UUIDs / long hex
        if lower.range(of: #"^[0-9a-f-]{16,}$"#, options: .regularExpression) != nil { return true }
        return false
    }

    static func redundantTraitWord(in raw: String, role: InspectableElement.Role, type: String) -> String? {
        let label = raw.lowercased()
        let words: [String]
        switch (role, type) {
        case (.control, "link"): words = ["link", "링크"]
        case (.control, _): words = ["button", "btn", "버튼"]
        case (.image, _): words = ["image", "picture", "icon", "이미지", "아이콘"]
        default: return nil
        }
        for w in words {
            // The whole label being the trait word is a poor label, not redundancy.
            if label == w { return nil }
            let isHangul = w.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
            if isHangul {
                // "닫기 버튼", "닫기버튼"
                if label.hasSuffix(w) { return w }
            } else if label.hasSuffix(" " + w) || label.hasPrefix(w + " ") {
                return w
            }
        }
        return nil
    }

    static func format(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : String(format: "%.1f", v)
    }

    // MARK: Merging with Apple's audit

    /// Drops custom findings that duplicate an Apple finding on the same element.
    public static func merge(apple: [AuditIssue], custom: [AuditIssue]) -> [AuditIssue] {
        let overlaps: [IssueCategory: Set<IssueCategory>] = [
            .missingLabel: [.elementDescription],
            .poorLabel: [.elementDescription],
            .hitRegion: [.hitRegion],
        ]
        let kept = custom.filter { c in
            guard let related = overlaps[c.category], let cf = c.element?.frame else { return true }
            return !apple.contains { a in
                guard related.contains(a.category), let af = a.element?.frame else { return false }
                return af.iou(cf) > 0.6
            }
        }
        return (apple + kept).sorted { $0.severity.rank < $1.severity.rank }
    }
}
