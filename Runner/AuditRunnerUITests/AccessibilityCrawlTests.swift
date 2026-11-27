import XCTest
import AuditModel

/// The single test the Mac side runs:
/// `-only-testing:AuditRunnerUITests/AccessibilityCrawlTests/testCrawlAndAudit`
final class AccessibilityCrawlTests: XCTestCase {
    override func setUp() {
        super.setUp()
        // A crawl touches many unknown elements; one failed query must not abort the run.
        continueAfterFailure = true
    }

    @MainActor
    func testCrawlAndAudit() throws {
        let config = try Self.loadConfig()
        guard !config.bundleID.isEmpty else {
            XCTFail("Config has no bundleID")
            return
        }
        try ScreenCrawler(config: config).run()
    }

    /// Config lookup order: env var (TEST_RUNNER_ prefix stripped by xcodebuild) → xctestrun-injected var → fixed /tmp path.
    static func loadConfig() throws -> CrawlerConfig {
        let env = ProcessInfo.processInfo.environment
        let candidates = [
            env[CrawlerConfig.environmentKey],
            env["TEST_RUNNER_\(CrawlerConfig.environmentKey)"],
            CrawlerConfig.fallbackPath,
        ].compactMap { $0 }.filter { !$0.isEmpty }

        for path in candidates where FileManager.default.fileExists(atPath: path) {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            return try JSONDecoder().decode(CrawlerConfig.self, from: data)
        }
        throw NSError(domain: "A11yAuditor", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "No crawler config found. Looked at: \(candidates.joined(separator: ", "))",
        ])
    }
}
