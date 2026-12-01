import Foundation

public struct Simulator: Identifiable, Hashable, Sendable {
    public var udid: String
    public var name: String
    public var platform: String
    public var version: [Int]
    public var state: String

    public var id: String { udid }
    public var isBooted: Bool { state == "Booted" }
    public var runtimeName: String { "\(platform) \(version.map(String.init).joined(separator: "."))" }
    public var displayName: String { "\(name) (\(runtimeName))" }
}

public enum SimulatorService {
    /// performAccessibilityAudit needs iOS 17+.
    public static let minimumMajorVersion = 17

    public static func available() async throws -> [Simulator] {
        let result = try await Shell.run("xcrun", ["simctl", "list", "devices", "available", "-j"], mergeStderr: false)
        return try parse(Data(result.output.utf8))
    }

    /// Parses `simctl list devices -j`, keeps iOS ≥ 17, newest runtime first, iPhones before iPads.
    public static func parse(_ data: Data) throws -> [Simulator] {
        struct Root: Decodable { let devices: [String: [Device]] }
        struct Device: Decodable {
            let udid: String
            let name: String
            let state: String
            let isAvailable: Bool?
        }
        let root = try JSONDecoder().decode(Root.self, from: data)
        var sims: [Simulator] = []
        for (runtime, devices) in root.devices {
            // com.apple.CoreSimulator.SimRuntime.iOS-17-5
            guard let last = runtime.split(separator: ".").last else { continue }
            let parts = last.split(separator: "-")
            guard parts.count >= 2, parts[0] == "iOS" else { continue }
            let version = parts.dropFirst().compactMap { Int($0) }
            guard let major = version.first, major >= minimumMajorVersion else { continue }
            for d in devices where d.isAvailable ?? true {
                sims.append(Simulator(udid: d.udid, name: d.name, platform: "iOS", version: version, state: d.state))
            }
        }
        return sims.sorted { a, b in
            if a.version != b.version { return b.version.lexicographicallyPrecedes(a.version) }
            let ai = a.name.hasPrefix("iPhone"), bi = b.name.hasPrefix("iPhone")
            if ai != bi { return ai }
            return a.name < b.name
        }
    }

    /// Already-booted iPhone first (fast), else the newest iPhone, else anything.
    public static func preferred(from sims: [Simulator]) -> Simulator? {
        sims.first { $0.isBooted && $0.name.hasPrefix("iPhone") }
            ?? sims.first { $0.name.hasPrefix("iPhone") && !$0.name.contains("SE") }
            ?? sims.first
    }

    public static func boot(_ sim: Simulator) async throws {
        if !sim.isBooted {
            // Exit code 149 = already booted; tolerate.
            _ = try await Shell.run("xcrun", ["simctl", "boot", sim.udid], allowFailure: true)
        }
        try await Shell.run("xcrun", ["simctl", "bootstatus", sim.udid, "-b"])
    }

    public static func install(_ appURL: URL, on sim: Simulator) async throws {
        try await Shell.run("xcrun", ["simctl", "install", sim.udid, appURL.path])
    }

    public static func terminate(_ bundleID: String, on sim: Simulator) async {
        _ = try? await Shell.run("xcrun", ["simctl", "terminate", sim.udid, bundleID], allowFailure: true)
    }

    /// "light" or "dark"; nil when the simulator doesn't answer.
    public static func appearance(of sim: Simulator) async -> String? {
        let r = try? await Shell.run("xcrun", ["simctl", "ui", sim.udid, "appearance"], mergeStderr: false, allowFailure: true)
        guard let r, r.status == 0 else { return nil }
        let value = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["light", "dark"].contains(value) ? value : nil
    }

    public static func setAppearance(_ appearance: String, on sim: Simulator) async {
        _ = try? await Shell.run("xcrun", ["simctl", "ui", sim.udid, "appearance", appearance], allowFailure: true)
    }

    public static func isInstalled(_ bundleID: String, on sim: Simulator) async -> Bool {
        let r = try? await Shell.run("xcrun", ["simctl", "get_app_container", sim.udid, bundleID], allowFailure: true)
        return r?.status == 0
    }
}
