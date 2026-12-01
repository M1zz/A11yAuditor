import XCTest
@testable import AuditModel

final class UserGroupTests: XCTestCase {
    private func unlabeledTinyButton() -> InspectableElement {
        InspectableElement(type: "button", role: .control, label: "",
                           frame: AuditRect(x: 0, y: 0, width: 20, height: 20))
    }

    func testBlindOnlyRunsLabelChecks() {
        var config = CrawlerConfig()
        config.apply(groups: [.blind])
        XCTAssertEqual(config.appleAuditTypes, ["elementDetection", "sufficientElementDescription", "trait"])
        XCTAssertTrue(config.checkLabels)
        XCTAssertFalse(config.checkTouchTargets)

        let rules = AccessibilityRules(checkLabels: config.checkLabels, checkTouchTargets: config.checkTouchTargets)
        let categories = Set(rules.evaluate([unlabeledTinyButton()]).map(\.category))
        XCTAssertTrue(categories.contains(.missingLabel))
        XCTAssertFalse(categories.contains(.hitRegion))
    }

    func testMotorOnlyRunsTouchTargetChecks() {
        var config = CrawlerConfig()
        config.apply(groups: [.motor])
        XCTAssertEqual(config.appleAuditTypes, ["hitRegion"])
        XCTAssertFalse(config.checkLabels)
        XCTAssertTrue(config.checkTouchTargets)

        let rules = AccessibilityRules(checkLabels: config.checkLabels, checkTouchTargets: config.checkTouchTargets)
        let categories = Set(rules.evaluate([unlabeledTinyButton()]).map(\.category))
        XCTAssertEqual(categories, [.hitRegion])
    }

    func testOverlappingGroupsDoNotDuplicateAudits() {
        var config = CrawlerConfig()
        config.apply(groups: [.lowVision, .colorVision])
        XCTAssertEqual(config.appleAuditTypes, ["contrast", "dynamicType", "textClipped"])
        XCTAssertFalse(config.runCustomRules)
    }

    func testEveryoneEqualsFullDefault() {
        var config = CrawlerConfig()
        config.apply(groups: Set(UserGroup.allCases))
        XCTAssertEqual(config.appleAuditTypes, CrawlerConfig.allAppleAuditTypes)
        XCTAssertTrue(config.checkLabels && config.checkTouchTargets && config.runCustomRules)
    }

    func testOldConfigJSONDecodesWithNewFlagsOn() throws {
        let json = #"{"bundleID":"x","runCustomRules":true}"#.data(using: .utf8)!
        let config = try JSONDecoder().decode(CrawlerConfig.self, from: json)
        XCTAssertTrue(config.checkLabels && config.checkTouchTargets)
    }
}
