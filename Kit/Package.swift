// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "A11yAuditorKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        // Platform-neutral: report schema, crawler config, rule engine. Used by the iOS runner AND the Mac side.
        .library(name: "AuditModel", targets: ["AuditModel"]),
        // macOS only: simctl / xcodebuild orchestration and report rendering.
        .library(name: "AuditKit", targets: ["AuditKit"]),
        .executable(name: "a11y-audit", targets: ["a11y-audit"]),
    ],
    targets: [
        .target(name: "AuditModel"),
        .target(name: "AuditKit", dependencies: ["AuditModel"]),
        .executableTarget(name: "a11y-audit", dependencies: ["AuditKit"]),
        .testTarget(name: "AuditModelTests", dependencies: ["AuditModel"]),
        .testTarget(name: "AuditKitTests", dependencies: ["AuditKit"]),
    ]
)
