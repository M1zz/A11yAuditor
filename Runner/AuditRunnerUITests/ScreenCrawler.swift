import XCTest
import AuditModel

/// Depth-first explorer: visits each distinct screen once, audits it, then returns to the parent
/// (back button → dismiss → relaunch + replay path) to try the next action.
@MainActor
final class ScreenCrawler {
    private struct Capture {
        let nodes: [SnapshotNode]
        let visible: [SnapshotNode]
        let signature: ScreenSignature
        let appFrame: CGRect
    }

    private let config: CrawlerConfig
    private let app: XCUIApplication
    private let springboard: XCUIApplication
    private let outputURL: URL
    private let screensURL: URL
    private let rules: AccessibilityRules
    private let appleAuditTypes: XCUIAccessibilityAuditType
    private let startedAt: Date
    private let deadline: Date

    private var report: AuditReport
    private var known: [ScreenSignature] = []
    private var stopReason: String?

    init(config: CrawlerConfig) {
        self.config = config
        self.app = XCUIApplication(bundleIdentifier: config.bundleID)
        self.springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        self.outputURL = URL(fileURLWithPath: config.outputDirectory, isDirectory: true)
        self.screensURL = outputURL.appendingPathComponent("screens", isDirectory: true)
        self.rules = AccessibilityRules(minTouchTarget: config.minTouchTarget)
        self.appleAuditTypes = Self.auditTypes(from: config.appleAuditTypes)
        self.startedAt = Date()
        self.deadline = Date().addingTimeInterval(config.timeBudgetSeconds)
        self.report = AuditReport(bundleID: config.bundleID, deviceName: config.deviceName, osVersion: config.osVersion)
    }

    // MARK: - Entry point

    func run() throws {
        try FileManager.default.createDirectory(at: screensURL, withIntermediateDirectories: true)
        log("Starting crawl of \(config.bundleID) — max \(config.maxScreens) screens, depth \(config.maxDepth), \(Int(config.timeBudgetSeconds))s budget")

        app.launchArguments = config.launchArguments
        app.launchEnvironment = config.launchEnvironment
        app.launch()
        guard app.wait(for: .runningForeground, timeout: 20) else {
            report.notes.append("App did not reach the foreground. Is \(config.bundleID) installed on this simulator?")
            finish(reason: "launch failed")
            return
        }
        settle()

        explore(path: [], depth: 0)
        finish(reason: stopReason ?? "explored all reachable screens")
    }

    // MARK: - Exploration

    private func explore(path: [ElementLocator], depth: Int) {
        if budgetExhausted() { return }
        handleSystemAlerts()
        guard let current = capture() else { return }
        if isKnown(current.signature) { return }

        record(current, path: path)
        guard depth < config.maxDepth else { return }

        let candidates = actionCandidates(current)
        for candidate in candidates {
            if budgetExhausted() { return }
            guard returnTo(path: path, signature: current.signature) else {
                report.notes.append("Could not return to \"\(screenTitle(current.visible))\"; skipped its remaining actions.")
                return
            }

            guard tap(candidate) else { continue }
            report.stats.actionsTaken += 1
            settle()

            if app.state != .runningForeground {
                report.notes.append("\(candidate) left the app (opened another app or Safari).")
                relaunch()
                continue
            }
            handleSystemAlerts()

            guard let after = capture() else { continue }
            if after.signature.similarity(to: current.signature) >= config.sameScreenThreshold { continue }
            if isKnown(after.signature) { continue }

            explore(path: path + [candidate], depth: depth + 1)
        }
    }

    private func actionCandidates(_ capture: Capture) -> [ElementLocator] {
        let tappable: Set<UInt> = [
            XCUIElement.ElementType.button.rawValue,
            XCUIElement.ElementType.cell.rawValue,
            XCUIElement.ElementType.link.rawValue,
            XCUIElement.ElementType.menuItem.rawValue,
        ]
        var content: [ElementLocator] = []
        var bars: [ElementLocator] = []
        var seen = Set<String>()
        var cells = 0

        for node in capture.visible where tappable.contains(node.type.rawValue) {
            guard node.isEnabled, !node.isInKeyboard else { continue }
            if node.identifier == "BackButton" { continue }
            if config.isDenied(label: node.label, identifier: node.identifier) { continue }
            if node.type == .cell {
                cells += 1
                if cells > config.maxCellsPerScreen { continue }
            }
            let dedupeKey = "\(node.type.rawValue)|\(node.identifier)|\(node.label)|\(Int(node.frame.midX))|\(Int(node.frame.midY))"
            guard seen.insert(dedupeKey).inserted else { continue }

            if node.isInSystemBar { bars.append(node.locator) } else { content.append(node.locator) }
        }
        // Content first, then nav/tab bars (tab switches are explored last so their subtrees stay shallow).
        return Array((content + bars).prefix(config.maxActionsPerScreen))
    }

    // MARK: - Recording

    private func record(_ capture: Capture, path: [ElementLocator]) {
        let index = report.screens.count
        let title = screenTitle(capture.visible, fallbackIndex: index)
        log("Screen \(index + 1): \(title) (\(capture.visible.count) elements)")

        var screenshotFile: String?
        let fileName = String(format: "screen-%03d.png", index)
        do {
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: screensURL.appendingPathComponent(fileName))
            screenshotFile = "screens/\(fileName)"
        } catch {
            report.notes.append("Screenshot failed for screen \(index + 1): \(error.localizedDescription)")
        }

        var errors: [String] = []
        let apple = runAppleAudit(errors: &errors)
        let custom = config.runCustomRules ? rules.evaluate(capture.visible.map(\.inspectable)) : []
        let issues = AccessibilityRules.merge(apple: apple, custom: custom)

        report.screens.append(ScreenResult(
            index: index,
            title: title,
            path: path.map(\.description),
            screenSize: AuditSize(width: Double(capture.appFrame.width), height: Double(capture.appFrame.height)),
            screenshotFile: screenshotFile,
            elementCount: capture.visible.count,
            issues: issues,
            auditErrors: errors
        ))
        known.append(capture.signature)
        log("  → \(issues.count) issue(s): \(issues.filter { $0.severity == .critical }.count) critical")
        writeReport()
    }

    private func runAppleAudit(errors: inout [String]) -> [AuditIssue] {
        guard !appleAuditTypes.isEmpty else { return [] }
        var raw: [XCUIAccessibilityAuditIssue] = []
        do {
            try app.performAccessibilityAudit(for: appleAuditTypes) { issue in
                raw.append(issue)
                return true // handled → don't fail the test; we only collect
            }
        } catch {
            errors.append("performAccessibilityAudit: \(error.localizedDescription)")
        }
        return raw.map { issue in
            let category = Self.category(for: issue.auditType)
            var element: ElementInfo?
            if let el = issue.element, let snap = try? el.snapshot() {
                element = ElementInfo(snapshot: snap)
            }
            return AuditIssue(
                source: .apple,
                category: category,
                message: issue.compactDescription,
                detail: issue.detailedDescription,
                element: element
            )
        }
    }

    private func finish(reason: String) {
        report.finishedAt = Date()
        report.stats.durationSeconds = Date().timeIntervalSince(startedAt)
        report.stats.stopReason = reason
        writeReport()
        log("Finished: \(report.screens.count) screens, \(report.allIssues.count) issues — \(reason)")
    }

    private func writeReport() {
        report.stats.durationSeconds = Date().timeIntervalSince(startedAt)
        do {
            try AuditJSON.write(report, to: outputURL.appendingPathComponent("report.json"))
        } catch {
            log("Failed to write report.json: \(error.localizedDescription)")
        }
    }

    // MARK: - Navigation

    private func returnTo(path: [ElementLocator], signature: ScreenSignature) -> Bool {
        if isOn(signature) { return true }

        // 1) Cheap ways back: alert cancel, nav back, sheet swipe-down.
        for attempt in 0..<3 {
            switch attempt {
            case 0: dismissInAppAlert()
            case 1: tapNavigationBack()
            default: swipeDownSheet()
            }
            settle()
            if isOn(signature) { return true }
        }

        // 2) Reliable way back: relaunch and replay the path from the root.
        relaunch()
        for step in path {
            guard tap(step) else { return false }
            settle()
            handleSystemAlerts()
        }
        return isOn(signature)
    }

    private func isOn(_ signature: ScreenSignature) -> Bool {
        guard app.state == .runningForeground, let current = capture() else { return false }
        return current.signature.similarity(to: signature) >= config.sameScreenThreshold
    }

    private func relaunch() {
        report.stats.relaunches += 1
        app.terminate()
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 20)
        settle()
        handleSystemAlerts()
    }

    private func tapNavigationBack() {
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == %@", "BackButton")).firstMatch
        if back.exists && back.isHittable {
            back.tap()
            return
        }
        // Leftmost nav-bar button (custom back / close).
        let navBar = app.navigationBars.firstMatch
        guard navBar.exists else { return }
        let first = navBar.buttons.element(boundBy: 0)
        if first.exists, first.isHittable, first.frame.minX < 80,
           !config.isDenied(label: first.label, identifier: first.identifier) {
            first.tap()
        }
    }

    private func dismissInAppAlert() {
        let alert = app.alerts.firstMatch
        guard alert.exists else { return }
        for label in ["Cancel", "취소", "Close", "닫기", "OK", "확인", "Not Now", "나중에"] {
            let b = alert.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            if b.exists { b.tap(); return }
        }
    }

    private func swipeDownSheet() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @discardableResult
    private func tap(_ locator: ElementLocator) -> Bool {
        let element = locator.resolve(in: app)
        if element.waitForExistence(timeout: 2), element.isHittable {
            element.tap()
            return true
        }
        // Fallback: tap where we saw it.
        guard !locator.frame.isEmpty else { return false }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: locator.frame.midX, dy: locator.frame.midY)).tap()
        return true
    }

    private func handleSystemAlerts() {
        let alert = springboard.alerts.firstMatch
        guard alert.exists else { return }
        let labels: [String]
        switch config.alertPolicy {
        case .allow:
            labels = ["Allow While Using App", "Allow Once", "Allow", "OK", "앱을 사용하는 동안 허용", "한 번 허용", "허용", "확인"]
        case .deny:
            labels = ["Don’t Allow", "Don't Allow", "허용 안 함", "Cancel", "취소"]
        }
        for label in labels {
            let b = alert.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            if b.exists {
                log("System alert → \(label)")
                b.tap()
                settle()
                return
            }
        }
        let buttons = alert.buttons
        if buttons.count > 0 {
            buttons.element(boundBy: config.alertPolicy == .allow ? buttons.count - 1 : 0).tap()
            settle()
        }
    }

    // MARK: - Capture helpers

    private func capture() -> Capture? {
        guard let snapshot = try? app.snapshot() else { return nil }
        let appFrame = snapshot.frame
        let nodes = SnapshotFlattener.flatten(snapshot)
        let visible = nodes.filter { n in
            n.frame.width > 0 && n.frame.height > 0 && n.frame.intersects(appFrame)
        }
        return Capture(
            nodes: nodes,
            visible: visible,
            signature: ScreenSignature(elements: visible.map(\.inspectable)),
            appFrame: appFrame
        )
    }

    private func isKnown(_ signature: ScreenSignature) -> Bool {
        known.contains { $0.similarity(to: signature) >= config.sameScreenThreshold }
    }

    private func screenTitle(_ nodes: [SnapshotNode], fallbackIndex: Int? = nil) -> String {
        if let alert = nodes.first(where: { $0.type == .alert }) {
            return "Alert: \(alert.label.isEmpty ? alert.identifier : alert.label)"
        }
        if let nav = nodes.first(where: { $0.type == .navigationBar }) {
            if !nav.identifier.isEmpty { return nav.identifier }
            if let text = nodes.first(where: { $0.type == .staticText && $0.ancestors.contains(.navigationBar) && !$0.label.isEmpty }) {
                return text.label
            }
        }
        if let text = nodes.first(where: { $0.type == .staticText && !$0.label.isEmpty && !$0.isInSystemBar }) {
            return String(text.label.prefix(40))
        }
        return "Screen \((fallbackIndex ?? report.screens.count) + 1)"
    }

    private func settle() {
        Thread.sleep(forTimeInterval: config.settleDelay)
    }

    private func budgetExhausted() -> Bool {
        if report.screens.count >= config.maxScreens {
            stopReason = "reached max screens (\(config.maxScreens))"
            return true
        }
        if Date() >= deadline {
            stopReason = "time budget of \(Int(config.timeBudgetSeconds))s used up"
            return true
        }
        return false
    }

    private func log(_ message: String) {
        // xcodebuild relays runner stdout; the Mac side keys progress off this prefix.
        print("[A11Y] \(message)")
    }

    // MARK: - Audit type mapping

    static func auditTypes(from names: [String]) -> XCUIAccessibilityAuditType {
        var types: XCUIAccessibilityAuditType = []
        for name in names {
            switch name {
            case "contrast": types.insert(.contrast)
            case "elementDetection": types.insert(.elementDetection)
            case "hitRegion": types.insert(.hitRegion)
            case "sufficientElementDescription": types.insert(.sufficientElementDescription)
            case "dynamicType": types.insert(.dynamicType)
            case "textClipped": types.insert(.textClipped)
            case "trait": types.insert(.trait)
            default: break
            }
        }
        return types
    }

    static func category(for type: XCUIAccessibilityAuditType) -> IssueCategory {
        switch type {
        case .contrast: return .contrast
        case .elementDetection: return .elementDetection
        case .hitRegion: return .hitRegion
        case .sufficientElementDescription: return .elementDescription
        case .dynamicType: return .dynamicType
        case .textClipped: return .textClipped
        case .trait: return .trait
        default: return .other
        }
    }
}
