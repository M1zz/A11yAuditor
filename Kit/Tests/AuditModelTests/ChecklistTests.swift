import XCTest
@testable import AuditModel

final class ChecklistTests: XCTestCase {
    private func report(issues: [AuditIssue] = [], checks: [String]? = CrawlerConfig().checkNames,
                        variants: [AuditVariant] = [.dark, .largeText]) -> AuditReport {
        var screen = ScreenResult(index: 0, title: "Home", path: [], screenSize: AuditSize(width: 390, height: 844),
                                  screenshotFile: nil, elementCount: 10, issues: issues)
        screen.variantsAudited = variants
        var report = AuditReport(bundleID: "test", screens: [screen])
        report.checksRun = checks
        return report
    }

    private func status(_ item: ChecklistItem, in report: AuditReport) -> ChecklistStatus {
        Checklist.evaluate(report, language: .en).first { $0.item == item }!.status
    }

    func testCleanRunPassesAutomatedItemsAndKeepsManualOnes() {
        let r = report()
        XCTAssertEqual(status(.contrast, in: r), .pass)
        XCTAssertEqual(status(.labels, in: r), .pass)
        XCTAssertEqual(status(.lightDark, in: r), .likelyPass)
        XCTAssertEqual(status(.focusOrder, in: r), .likelyPass)
        XCTAssertEqual(status(.colorNotOnly, in: r), .manual)
        XCTAssertEqual(status(.gestureAlternatives, in: r), .manual)
    }

    func testFindingsFailTheMatchingItemOnly() {
        let r = report(issues: [
            AuditIssue(source: .apple, category: .contrast, message: "low"),
            AuditIssue(source: .apple, category: .contrast, message: "low in dark", variant: .dark),
            AuditIssue(source: .apple, category: .textClipped, message: "clipped", variant: .largeText),
        ])
        XCTAssertEqual(status(.contrast, in: r), .fail)
        XCTAssertEqual(status(.lightDark, in: r), .fail)
        XCTAssertEqual(status(.layoutAdapts, in: r), .fail)
        XCTAssertEqual(status(.noTruncation, in: r), .pass)
        XCTAssertEqual(status(.labels, in: r), .pass)
    }

    func testSwitchedOffOrUnreachedChecksAreNotReportedAsGood() {
        var config = CrawlerConfig()
        config.apply(groups: [.motor])
        let off = report(checks: config.checkNames, variants: [])
        XCTAssertEqual(status(.contrast, in: off), .notChecked)
        XCTAssertEqual(status(.lightDark, in: off), .notChecked)
        XCTAssertEqual(status(.touchTargets, in: off), .pass)

        // Dark Mode was requested but no screen was actually captured in it.
        XCTAssertEqual(status(.lightDark, in: report(variants: [])), .notChecked)
        XCTAssertEqual(status(.contrast, in: AuditReport(bundleID: "empty")), .notChecked)
    }

    func testOldReportsWithoutCheckListStillEvaluate() {
        let r = report(checks: nil, variants: [])
        XCTAssertEqual(status(.contrast, in: r), .pass)
        XCTAssertEqual(status(.lightDark, in: r), .notChecked)
        XCTAssertEqual(status(.focusOrder, in: r), .notChecked)
    }

    func testReadingOrderFlagsSiblingThatSitsAboveThePreviousOne() {
        func el(_ label: String, y: Double, id: Int) -> InspectableElement {
            InspectableElement(type: "staticText", role: .text, label: label,
                               frame: AuditRect(x: 0, y: y, width: 100, height: 20), nodeID: id, parentID: 1)
        }
        let rules = AccessibilityRules()
        XCTAssertTrue(rules.checkReadingOrder([el("A", y: 100, id: 2), el("B", y: 140, id: 3)]).isEmpty)
        let flagged = rules.checkReadingOrder([el("A", y: 300, id: 2), el("B", y: 100, id: 3)])
        XCTAssertEqual(flagged.map(\.category), [.focusOrder])
    }

    func testImageWithFileNameCountsAgainstDecorativeImages() {
        let image = InspectableElement(type: "image", role: .image, label: "hero_banner",
                                       frame: AuditRect(x: 0, y: 0, width: 100, height: 100))
        let issues = AccessibilityRules().evaluate([image])
        XCTAssertEqual(issues.map(\.category), [.decorativeImage])
        XCTAssertEqual(ChecklistItem.item(for: issues[0]), .decorativeImages)
    }
}
