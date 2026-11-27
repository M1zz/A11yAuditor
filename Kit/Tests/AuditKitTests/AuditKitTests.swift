import XCTest
@testable import AuditKit

final class SimulatorParsingTests: XCTestCase {
    func testParsesAndSortsIOS17Plus() throws {
        let json = """
        {"devices":{
          "com.apple.CoreSimulator.SimRuntime.iOS-16-4":[{"udid":"A","name":"iPhone 14","state":"Shutdown","isAvailable":true}],
          "com.apple.CoreSimulator.SimRuntime.iOS-17-5":[{"udid":"B","name":"iPad Air","state":"Shutdown","isAvailable":true},
                                                          {"udid":"C","name":"iPhone 15","state":"Booted","isAvailable":true}],
          "com.apple.CoreSimulator.SimRuntime.iOS-18-1":[{"udid":"D","name":"iPhone 16 Pro","state":"Shutdown","isAvailable":true}],
          "com.apple.CoreSimulator.SimRuntime.watchOS-11-0":[{"udid":"E","name":"Apple Watch","state":"Shutdown","isAvailable":true}]
        }}
        """
        let sims = try SimulatorService.parse(Data(json.utf8))
        XCTAssertEqual(sims.map(\.udid), ["D", "C", "B"])
        XCTAssertEqual(SimulatorService.preferred(from: sims)?.udid, "C") // booted iPhone wins
        XCTAssertEqual(sims.first?.runtimeName, "iOS 18.1")
    }
}

final class BuildSettingsTests: XCTestCase {
    func testPicksAppProduct() {
        let json = """
        [{"target":"Widget","buildSettings":{"WRAPPER_EXTENSION":"appex","TARGET_BUILD_DIR":"/b","FULL_PRODUCT_NAME":"Widget.appex"}},
         {"target":"MyApp","buildSettings":{"WRAPPER_EXTENSION":"app","TARGET_BUILD_DIR":"/b","FULL_PRODUCT_NAME":"MyApp.app","PRODUCT_TYPE":"com.apple.product-type.application"}}]
        """
        XCTAssertEqual(AppBuilder.appProductURL(fromBuildSettingsJSON: Data(json.utf8))?.path, "/b/MyApp.app")
    }

    func testInjectsEnvironmentIntoXCTestRunV2() throws {
        let plist: [String: Any] = [
            "TestConfigurations": [["TestTargets": [["BlueprintName": "AuditRunnerUITests", "TestBundlePath": "__TESTROOT__/x.xctest"]]]],
            "__xctestrun_metadata__": ["FormatVersion": 2],
        ]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = dir.appendingPathComponent("in.xctestrun"), dst = dir.appendingPathComponent("out.xctestrun")
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: src)

        try RunnerBuilder.injectEnvironment(["A11Y_CONFIG_PATH": "/tmp/c.json"], into: src, writingTo: dst)

        let out = try PropertyListSerialization.propertyList(from: Data(contentsOf: dst), format: nil) as? [String: Any]
        let target = ((out?["TestConfigurations"] as? [[String: Any]])?.first?["TestTargets"] as? [[String: Any]])?.first
        XCTAssertEqual((target?["TestingEnvironmentVariables"] as? [String: String])?["A11Y_CONFIG_PATH"], "/tmp/c.json")
    }
}

final class RendererTests: XCTestCase {
    private func sampleReport() -> AuditReport {
        let el = ElementInfo(type: "button", label: "<script>", identifier: "x", frame: AuditRect(x: 10, y: 20, width: 24, height: 24))
        let issue = AuditIssue(source: .custom, category: .hitRegion, message: "Touch target is 24×24 pt", element: el)
        return AuditReport(bundleID: "com.example", screens: [
            ScreenResult(index: 0, title: "Home", path: [], screenSize: AuditSize(width: 390, height: 844),
                         screenshotFile: "screens/screen-000.png", elementCount: 3, issues: [issue]),
        ])
    }

    func testHTMLEscapesAndContainsOverlay() {
        let html = HTMLReportRenderer().render(sampleReport())
        XCTAssertFalse(html.contains("\"<script>\""))
        XCTAssertTrue(html.contains("&lt;script&gt;"))
        XCTAssertTrue(html.contains("class=\"box sev-warning\""))
        XCTAssertTrue(html.contains("screens/screen-000.png"))
    }

    func testMarkdownSummary() {
        let md = MarkdownReportRenderer().render(sampleReport())
        XCTAssertTrue(md.contains("Touch target too small"))
        XCTAssertTrue(md.contains("| 0 | 1 | 0 | 1 |"))
    }
}
