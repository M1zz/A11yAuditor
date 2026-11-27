import XCTest
@testable import AuditModel

final class AccessibilityRulesTests: XCTestCase {
    private let rules = AccessibilityRules(minTouchTarget: 44)

    private func button(_ label: String, w: Double = 60, h: Double = 44, id: String = "", systemBar: Bool = false, y: Double = 100) -> InspectableElement {
        InspectableElement(type: "button", role: .control, label: label, identifier: id,
                           frame: AuditRect(x: 20, y: y, width: w, height: h), isInSystemBar: systemBar)
    }

    func testMissingLabelIsCritical() {
        let issues = rules.evaluate([button("", id: "settingsBtn")])
        let missing = issues.first { $0.category == .missingLabel }
        XCTAssertNotNil(missing)
        XCTAssertEqual(missing?.severity, .critical)
        XCTAssertTrue(missing?.message.contains("settingsBtn") ?? false)
    }

    func testPlaceholderOnlyTextFieldIsWarning() {
        let field = InspectableElement(type: "textField", role: .textInput, placeholder: "Email",
                                       frame: AuditRect(x: 0, y: 0, width: 300, height: 44))
        let issue = rules.evaluate([field]).first { $0.category == .missingLabel }
        XCTAssertEqual(issue?.severity, .warning)
    }

    func testSmallTouchTarget() {
        let issues = rules.evaluate([button("Close", w: 24, h: 24)])
        XCTAssertTrue(issues.contains { $0.category == .hitRegion && $0.message.contains("24×24") })
    }

    func testSystemBarButtonsAreNotFlaggedForSize() {
        let issues = rules.evaluate([button("Edit", w: 30, h: 30, systemBar: true)])
        XCTAssertFalse(issues.contains { $0.category == .hitRegion })
    }

    func testFractionalRowHeightIsTolerated() {
        XCTAssertNil(rules.checkTouchTarget(button("Row", w: 320, h: 43.67)))
    }

    func testMachineLikeLabels() {
        for s in ["ic_close", "btn-back", "icon.png", "chevron.left", "square.and.arrow.up", "closeButton", "xmark"] {
            XCTAssertTrue(AccessibilityRules.isMachineLikeLabel(s), s)
        }
        for s in ["Close", "Settings", "iPhone", "닫기", "Add to cart", "1.5", "OK"] {
            XCTAssertFalse(AccessibilityRules.isMachineLikeLabel(s), s)
        }
    }

    func testRedundantTrait() {
        XCTAssertEqual(AccessibilityRules.redundantTraitWord(in: "Close button", role: .control, type: "button"), "button")
        XCTAssertEqual(AccessibilityRules.redundantTraitWord(in: "닫기 버튼", role: .control, type: "button"), "버튼")
        XCTAssertEqual(AccessibilityRules.redundantTraitWord(in: "닫기버튼", role: .control, type: "button"), "버튼")
        XCTAssertNil(AccessibilityRules.redundantTraitWord(in: "Button", role: .control, type: "button"))
        XCTAssertNil(AccessibilityRules.redundantTraitWord(in: "Buttons and switches", role: .control, type: "button"))
    }

    func testDuplicateLabels() {
        let issues = rules.evaluate([button("Edit", y: 100), button("Edit", y: 300)])
        XCTAssertEqual(issues.filter { $0.category == .ambiguousLabel }.count, 1)
    }

    func testMergeDropsCustomDuplicateOfApple() {
        let frame = AuditRect(x: 10, y: 10, width: 20, height: 20)
        let el = ElementInfo(type: "button", label: "", identifier: "", frame: frame)
        let apple = [AuditIssue(source: .apple, category: .elementDescription, message: "a", element: el)]
        let custom = [
            AuditIssue(source: .custom, category: .missingLabel, message: "c", element: el),
            AuditIssue(source: .custom, category: .ambiguousLabel, message: "d", element: el),
        ]
        let merged = AccessibilityRules.merge(apple: apple, custom: custom)
        XCTAssertEqual(merged.count, 2)
        XCTAssertFalse(merged.contains { $0.category == .missingLabel })
    }
}

final class ScreenSignatureTests: XCTestCase {
    private func text(_ s: String) -> InspectableElement {
        InspectableElement(type: "staticText", role: .text, label: s, frame: AuditRect(x: 0, y: 0, width: 10, height: 10))
    }

    func testDigitsAreIgnored() {
        let a = ScreenSignature(elements: [text("Inbox"), text("3 unread"), text("10:41")])
        let b = ScreenSignature(elements: [text("Inbox"), text("12 unread"), text("10:42")])
        XCTAssertEqual(a.similarity(to: b), 1)
    }

    func testDifferentScreens() {
        let a = ScreenSignature(elements: [text("Inbox"), text("Compose")])
        let b = ScreenSignature(elements: [text("Settings"), text("Privacy")])
        XCTAssertEqual(a.similarity(to: b), 0)
    }
}

final class ConfigAndReportTests: XCTestCase {
    func testConfigDecodesWithDefaults() throws {
        let json = #"{"bundleID":"com.example.app","maxScreens":5}"#
        let config = try JSONDecoder().decode(CrawlerConfig.self, from: Data(json.utf8))
        XCTAssertEqual(config.bundleID, "com.example.app")
        XCTAssertEqual(config.maxScreens, 5)
        XCTAssertEqual(config.maxDepth, 6)
        XCTAssertEqual(config.minTouchTarget, 44)
    }

    func testDenyKeywords() {
        let config = CrawlerConfig()
        XCTAssertTrue(config.isDenied(label: "Delete account", identifier: ""))
        XCTAssertTrue(config.isDenied(label: "계정 삭제", identifier: ""))
        XCTAssertFalse(config.isDenied(label: "Settings", identifier: "settings"))
    }

    func testGroupingAcrossScreens() throws {
        let el = ElementInfo(type: "button", label: "", identifier: "tab.home", frame: .zero)
        let issue = { AuditIssue(source: .custom, category: .missingLabel, message: "m", element: el) }
        let report = AuditReport(bundleID: "x", screens: [
            ScreenResult(index: 0, title: "A", path: [], screenSize: AuditSize(width: 390, height: 844), screenshotFile: nil, elementCount: 1, issues: [issue()]),
            ScreenResult(index: 1, title: "B", path: [], screenSize: AuditSize(width: 390, height: 844), screenshotFile: nil, elementCount: 1, issues: [issue()]),
        ])
        XCTAssertEqual(report.groupedIssues.count, 1)
        XCTAssertEqual(report.groupedIssues.first?.occurrences, 2)

        let data = try AuditJSON.encoder.encode(report)
        let decoded = try AuditJSON.decoder.decode(AuditReport.self, from: data)
        XCTAssertEqual(decoded.screens.count, 2)
        XCTAssertTrue(decoded.hasIssues(atLeast: .critical))
    }
}
