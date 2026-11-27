import Foundation

public struct ShellResult: Sendable {
    public let status: Int32
    public let output: String
    public let errorOutput: String
}

public enum ShellError: Error, LocalizedError {
    case launchFailed(command: String, reason: String)
    case nonZeroExit(command: String, status: Int32, tail: String)

    public var errorDescription: String? {
        switch self {
        case let .launchFailed(command, reason):
            return "Could not run `\(command)`: \(reason)"
        case let .nonZeroExit(command, status, tail):
            return "`\(command)` exited with \(status).\n\(tail)"
        }
    }
}

/// Thread-safe accumulator that also splits output into lines for streaming.
final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var pending = Data()
    private let limit: Int
    private let onLine: (@Sendable (String) -> Void)?

    init(limit: Int, onLine: (@Sendable (String) -> Void)?) {
        self.limit = limit
        self.onLine = onLine
    }

    func append(_ data: Data) {
        guard !data.isEmpty else { return }
        var lines: [String] = []
        lock.lock()
        buffer.append(data)
        if buffer.count > limit { buffer.removeFirst(buffer.count - limit) }
        if onLine != nil {
            pending.append(data)
            while let nl = pending.firstIndex(of: 0x0A) {
                let lineData = pending[pending.startIndex..<nl]
                lines.append(String(decoding: lineData, as: UTF8.self))
                pending.removeSubrange(pending.startIndex...nl)
            }
        }
        lock.unlock()
        lines.forEach { onLine?($0) }
    }

    func flush() {
        lock.lock()
        let rest = pending
        pending.removeAll()
        lock.unlock()
        if !rest.isEmpty { onLine?(String(decoding: rest, as: UTF8.self)) }
    }

    var text: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: buffer, as: UTF8.self)
    }
}

public enum Shell {
    /// Runs `executable` through /usr/bin/env so PATH lookup works (xcrun, xcodebuild, xcodegen).
    @discardableResult
    public static func run(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String] = [:],
        currentDirectory: URL? = nil,
        mergeStderr: Bool = true,
        allowFailure: Bool = false,
        outputLimit: Int = 16 * 1024 * 1024,
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [executable] + arguments
        var env = ProcessInfo.processInfo.environment
        env.merge(environment) { _, new in new }
        // GUI apps get a minimal PATH; make Homebrew tools (xcodegen) findable.
        let extra = ["/opt/homebrew/bin", "/usr/local/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        process.environment = env
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }

        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = mergeStderr ? out : err

        let outCollector = OutputCollector(limit: outputLimit, onLine: onLine)
        let errCollector = OutputCollector(limit: 1024 * 1024, onLine: nil)
        out.fileHandleForReading.readabilityHandler = { outCollector.append($0.availableData) }
        if !mergeStderr {
            err.fileHandleForReading.readabilityHandler = { errCollector.append($0.availableData) }
        }

        let command = ([executable] + arguments).joined(separator: " ")

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<ShellResult, Error>) in
                process.terminationHandler = { p in
                    out.fileHandleForReading.readabilityHandler = nil
                    err.fileHandleForReading.readabilityHandler = nil
                    outCollector.append(out.fileHandleForReading.readDataToEndOfFile())
                    if !mergeStderr { errCollector.append(err.fileHandleForReading.readDataToEndOfFile()) }
                    outCollector.flush()

                    let result = ShellResult(status: p.terminationStatus, output: outCollector.text, errorOutput: errCollector.text)
                    if p.terminationStatus != 0 && !allowFailure {
                        let tail = String((result.output + result.errorOutput).suffix(3000))
                        cont.resume(throwing: ShellError.nonZeroExit(command: command, status: p.terminationStatus, tail: tail))
                    } else {
                        cont.resume(returning: result)
                    }
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    cont.resume(throwing: ShellError.launchFailed(command: command, reason: error.localizedDescription))
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    /// True if `tool` resolves on PATH.
    public static func which(_ tool: String) async -> Bool {
        (try? await run("which", [tool], allowFailure: true).status == 0) ?? false
    }
}
