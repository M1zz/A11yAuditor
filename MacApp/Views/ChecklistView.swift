import AppKit
import AuditKit
import SwiftUI

/// Screenshots are shown many times (whole screen plus one close-up per finding), so decode each file once.
@MainActor
private enum ScreenshotCache {
    private static var images: [URL: CGImage] = [:]

    static func image(at url: URL) -> CGImage? {
        if let cached = images[url] { return cached }
        guard let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        images[url] = image
        return image
    }

    /// The part of the screenshot around `frame` (in points), with a little context on each side.
    static func closeUp(of frame: AuditRect, in screen: ScreenResult, variant: AuditVariant?, directory: URL) -> CGImage? {
        guard !frame.isEmpty, let file = screen.screenshot(for: variant) ?? screen.screenshotFile,
              let image = image(at: directory.appendingPathComponent(file)), screen.screenSize.width > 0 else { return nil }
        let scale = Double(image.width) / screen.screenSize.width
        let padding = 10.0
        let rect = CGRect(x: (frame.x - padding) * scale, y: (frame.y - padding) * scale,
                          width: (frame.width + padding * 2) * scale, height: (frame.height + padding * 2) * scale)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard rect.width > 1, rect.height > 1 else { return nil }
        return image.cropping(to: rect)
    }
}

/// The review checklist: what is done well, what needs work, and what a person still has to check.
/// Item texts come from AuditKit (shared with the HTML and Markdown reports), so they are shown verbatim.
struct ChecklistView: View {
    let report: AuditReport
    /// Where the report's screenshots live.
    let directory: URL
    let showScreen: (Int) -> Void

    /// The three groups a reader cares about; `likelyPass` counts as good, `notChecked` only shows under "All".
    enum Filter: String, CaseIterable, Identifiable {
        case fail, good, manual
        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .fail: return "Needs work"
            case .good: return "Done well"
            case .manual: return "Check by hand"
            }
        }
        var status: ChecklistStatus {
            switch self {
            case .fail: return .fail
            case .good: return .pass
            case .manual: return .manual
            }
        }
        func matches(_ status: ChecklistStatus) -> Bool {
            switch self {
            case .fail: return status == .fail
            case .good: return status == .pass || status == .likelyPass
            case .manual: return status == .manual
            }
        }
    }

    @State private var filter: Filter?
    private let language = ReportLanguage.current

    var body: some View {
        let results = Checklist.evaluate(report, language: language)
        let shown = results.filter { filter?.matches($0.status) ?? true }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                overview(results)
                ForEach(ChecklistSection.allCases) { section in
                    let all = results.results(in: section)
                    let items = shown.results(in: section)
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: section.title(language), results: all)
                            ForEach(items) { result in
                                ChecklistCard(result: result, report: report, directory: directory, language: language, showScreen: showScreen)
                            }
                        }
                    }
                }
                if shown.isEmpty {
                    Text("No items in this group.").foregroundStyle(.secondary)
                }
                Text("Automated checks find a subset of problems. Items marked “Check by hand” and “No problems found” still need a person with VoiceOver and large text on a device.")
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func overview(_ results: [ChecklistResult]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Checked \(report.screens.count) screens and found \(report.allIssues.count) problems.")
                .font(.title3)
            HStack(spacing: 12) {
                ForEach(Filter.allCases) { f in
                    let count = results.filter { f.matches($0.status) }.count
                    FilterTile(title: f.title, count: count, status: f.status, isOn: filter == f) {
                        filter = filter == f ? nil : f
                    }
                }
            }
            if let filter {
                Button { self.filter = nil } label: { Label("Show all items", systemImage: "line.3.horizontal.decrease.circle") }
                    .accessibilityHint(Text(filter.title))
            } else {
                Text("Select a number to see only those items.").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Overview

private struct FilterTile: View {
    let title: LocalizedStringKey
    let count: Int
    let status: ChecklistStatus
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: status.systemImage).font(.largeTitle).foregroundStyle(status.color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "\(count)").font(.largeTitle.bold()).foregroundStyle(status.color)
                    Text(title).font(.title3.weight(.semibold))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(status.color.opacity(isOn ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(status.color, lineWidth: isOn ? 2.5 : 0))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SectionHeader: View {
    let title: String
    let results: [ChecklistResult]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: title).font(.title2.bold())
            // One mark per item, in checklist order: the section's state at a glance.
            HStack(spacing: 4) {
                ForEach(results) { result in
                    Image(systemName: result.status.systemImage).foregroundStyle(result.status.color)
                }
            }
            .accessibilityHidden(true)
            Spacer()
        }
        .padding(.top, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Item card

private struct ChecklistCard: View {
    let result: ChecklistResult
    let report: AuditReport
    let directory: URL
    let language: ReportLanguage
    let showScreen: (Int) -> Void
    @State private var isExpanded = false

    private var status: ChecklistStatus { result.status }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy(duration: 0.2)) { isExpanded.toggle() } } label: { header }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
            if isExpanded {
                Divider().padding(.leading, 58)
                details.padding(.leading, 58).padding(.trailing, 16).padding(.vertical, 12)
            }
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12).fill(status.color).frame(width: 6)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: status.systemImage)
                .font(.title)
                .foregroundStyle(status.color)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: result.item.title(language))
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(verbatim: status.title(language)).fontWeight(.semibold).foregroundStyle(status.color)
                    Text(verbatim: "·").foregroundStyle(.secondary)
                    Text(verbatim: result.summary).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if status == .fail {
                Text(verbatim: "\(result.evidence.count)")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .background(status.color, in: Capsule())
                    .accessibilityHidden(true)
            }
            Image(systemName: "chevron.right")
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .accessibilityHidden(true)
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private struct Group: Identifiable {
        let screen: ScreenResult
        let variant: AuditVariant?
        let items: [ChecklistEvidence]
        var id: String { "\(screen.index)|\(variant?.rawValue ?? "")" }
    }

    /// Findings grouped by screen and by the condition they were found under (each has its own screenshot).
    private var groups: [Group] {
        Dictionary(grouping: result.evidence) { "\($0.screenIndex)|\($0.issue.variant?.rawValue ?? "")" }
            .values
            .compactMap { items -> Group? in
                guard let first = items.first, let screen = report.screens.first(where: { $0.index == first.screenIndex }) else { return nil }
                return Group(screen: screen, variant: first.issue.variant, items: Array(items.prefix(Self.maxPerScreen)))
            }
            .sorted { ($0.screen.index, $0.variant?.rawValue ?? "") < ($1.screen.index, $1.variant?.rawValue ?? "") }
    }

    private static let maxPerScreen = 12

    private var details: some View {
        VStack(alignment: .leading, spacing: 16) {
            let actions = result.actions(language)
            if !actions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("What to do", systemImage: "wrench.and.screwdriver.fill").font(.title3.weight(.semibold))
                    ForEach(actions, id: \.self) { action in
                        Label { Text(verbatim: action) } icon: { Image(systemName: "arrow.turn.down.right") }
                    }
                }
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.yellow.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            } else if status == .manual {
                VStack(alignment: .leading, spacing: 6) {
                    Label("What to do", systemImage: "hand.point.up.left.fill").font(.title3.weight(.semibold))
                    Text(verbatim: result.item.guide(language))
                }
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            }
            if status != .manual {
                Label { Text(verbatim: result.item.guide(language)) } icon: { Image(systemName: "info.circle") }
                    .foregroundStyle(.secondary)
            }
            if !groups.isEmpty {
                Text("Where it was found").font(.title3.weight(.semibold))
            }

            ForEach(groups) { group in
                HStack(alignment: .top, spacing: 16) {
                    EvidenceShot(screen: group.screen, variant: group.variant, directory: directory,
                                 items: group.items, color: status.color)
                        .frame(width: 250)
                    VStack(alignment: .leading, spacing: 8) {
                        Button { showScreen(group.screen.index) } label: {
                            HStack(spacing: 6) {
                                Text("Screen \(group.screen.index + 1)").fontWeight(.semibold)
                                Text(verbatim: group.screen.title).lineLimit(1)
                                Image(systemName: "arrow.right.circle")
                            }
                        }
                        .buttonStyle(.link)
                        .help(Text("Show this screen with the problems marked"))
                        if let variant = group.variant {
                            Text(verbatim: variant.displayName(language))
                                .foregroundStyle(.blue)
                                .padding(.horizontal, 6)
                                .overlay(Capsule().stroke(.blue))
                        }
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { offset, evidence in
                            EvidenceRow(number: offset + 1, evidence: evidence, language: language, color: status.color,
                                        closeUp: evidence.issue.element.flatMap {
                                            ScreenshotCache.closeUp(of: $0.frame, in: group.screen, variant: group.variant, directory: directory)
                                        })
                        }
                        let total = result.evidence.filter { $0.screenIndex == group.screen.index && $0.issue.variant == group.variant }.count
                        if total > group.items.count {
                            Text("…and \(total - group.items.count) more on this screen.").foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The screenshot the findings were made on, with a numbered box around each one.
private struct EvidenceShot: View {
    let screen: ScreenResult
    let variant: AuditVariant?
    let directory: URL
    let items: [ChecklistEvidence]
    let color: Color

    var body: some View {
        let size = CGSize(width: max(screen.screenSize.width, 1), height: max(screen.screenSize.height, 1))
        ZStack {
            if let file = screen.screenshot(for: variant) ?? screen.screenshotFile,
               let image = ScreenshotCache.image(at: directory.appendingPathComponent(file)) {
                Image(decorative: image, scale: 1).resizable()
            } else {
                Rectangle().fill(.quaternary).overlay(Text("No screenshot").foregroundStyle(.secondary))
            }
            // Dim everything except the marked areas, so the eye lands on the problems.
            Canvas { context, canvas in
                let sx = canvas.width / size.width, sy = canvas.height / size.height
                var path = Path(CGRect(origin: .zero, size: canvas))
                for evidence in items {
                    guard let f = evidence.issue.element?.frame, !f.isEmpty else { continue }
                    path.addRoundedRect(in: CGRect(x: f.x * sx - 2, y: f.y * sy - 2, width: f.width * sx + 4, height: f.height * sy + 4),
                                        cornerSize: CGSize(width: 4, height: 4))
                }
                context.fill(path, with: .color(.black.opacity(0.45)), style: FillStyle(eoFill: true))
            }
            GeometryReader { geo in
                let sx = geo.size.width / size.width
                let sy = geo.size.height / size.height
                ForEach(Array(items.enumerated()), id: \.element.id) { offset, evidence in
                    if let f = evidence.issue.element?.frame, !f.isEmpty {
                        RoundedRectangle(cornerRadius: 3)
                            .stroke(color, lineWidth: 2.5)
                            .frame(width: max(f.width * sx + 4, 8), height: max(f.height * sy + 4, 8))
                            .position(x: f.midX * sx, y: f.midY * sy)
                        // Sits on the box's top-left corner, nudged outward so it covers as little as possible.
                        NumberBadge(number: offset + 1, color: color)
                            .position(x: min(max(f.x * sx - 6, 11), geo.size.width - 11),
                                      y: min(max(f.y * sy - 6, 11), geo.size.height - 11))
                    }
                }
            }
        }
        .aspectRatio(size, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.separator))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Screenshot of \(screen.title) with \(items.count) marked problems"))
    }
}

private struct NumberBadge: View {
    let number: Int
    let color: Color

    var body: some View {
        Text(verbatim: "\(number)")
            .font(.body.bold())
            .foregroundStyle(.white)
            .frame(minWidth: 20, minHeight: 20)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

private struct EvidenceRow: View {
    let number: Int
    let evidence: ChecklistEvidence
    let language: ReportLanguage
    let color: Color
    /// The problem area cut out of the screenshot, so it can be recognised without hunting for the box.
    var closeUp: CGImage?

    /// What the element is, in everyday words: "Text “…”", "Button “…”".
    private var name: String {
        evidence.issue.element?.readableName(language) ?? evidence.issue.category.displayName(language)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(number)")
                .font(.body.bold())
                .foregroundStyle(.white)
                .frame(minWidth: 22, minHeight: 22)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).fontWeight(.medium).lineLimit(2)
                Text(verbatim: evidence.issue.explanation(language)).foregroundStyle(.secondary)
                if let closeUp {
                    // Fit into 320×64 keeping the shape, so the outline hugs the picture.
                    let zoom = min(320 / Double(closeUp.width), 64 / Double(closeUp.height))
                    Image(decorative: closeUp, scale: 1)
                        .resizable()
                        .frame(width: Double(closeUp.width) * zoom, height: Double(closeUp.height) * zoom)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(color, lineWidth: 1.5))
                        .padding(.top, 3)
                        .accessibilityHidden(true)
                }
            }
            .textSelection(.enabled)
        }
    }
}

extension ChecklistStatus {
    var color: Color {
        switch self {
        case .pass, .likelyPass: return .green
        case .fail: return .red
        case .manual: return .blue
        case .notChecked: return .secondary
        }
    }

    /// The shape differs per status, so the result doesn't depend on colour alone.
    var systemImage: String {
        switch self {
        case .pass: return "checkmark.circle.fill"
        case .likelyPass: return "checkmark.circle"
        case .fail: return "xmark.octagon.fill"
        case .manual: return "eye.circle"
        case .notChecked: return "minus.circle"
        }
    }
}
