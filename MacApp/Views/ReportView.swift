import AppKit
import AuditKit
import SwiftUI

struct ReportView: View {
    @Environment(AppModel.self) private var model
    let loaded: LoadedReport
    @State private var confirmDelete = false

    @State private var selectedScreen: Int?
    @State private var severities: Set<Severity> = Set(Severity.allCases)
    @State private var highlighted: String?
    @State private var mode: Mode = .checklist

    enum Mode: String, CaseIterable, Identifiable {
        case checklist, screens, unique
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .checklist: return "Checklist"
            case .screens: return "By screen"
            case .unique: return "Unique issues"
            }
        }
    }

    private var report: AuditReport { loaded.report }

    var body: some View {
        VStack(spacing: 0) {
            // The checklist has its own summary; severity filters only apply to the issue lists.
            if mode != .checklist {
                SummaryBar(report: report, severities: $severities)
                Divider()
            }
            CrawlNotesBanner(report: report)
            switch mode {
            case .checklist:
                ChecklistView(report: report, directory: loaded.directory) { index in
                    selectedScreen = index
                    mode = .screens
                }
            case .screens: screensView
            case .unique: uniqueView
            }
        }
        .navigationTitle(report.bundleID)
        .navigationSubtitle("\(report.deviceName ?? "") · \(report.osVersion ?? "")")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItemGroup {
                Button { model.openInBrowser(loaded.htmlURL) } label: { Label("Open HTML Report", systemImage: "safari") }
                Button { model.reveal(loaded.directory) } label: { Label("Reveal in Finder", systemImage: "folder") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Report", systemImage: "trash") }
                    .help(Text("Delete Report"))
            }
        }
        .confirmationDialog("Delete this report?", isPresented: $confirmDelete) {
            Button("Move to Trash", role: .destructive) { model.deleteRun(loaded.directory) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The report for \(report.bundleID) moves to the Trash. You can restore it from the Trash.")
        }
        .onAppear { if selectedScreen == nil { selectedScreen = report.screens.first?.index } }
    }

    // MARK: By screen

    private var screensView: some View {
        HStack(spacing: 0) {
            List(report.screens, selection: $selectedScreen) { screen in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(screen.index + 1). \(screen.title)").lineLimit(1)
                    HStack(spacing: 8) {
                        CountDot(color: .red, count: screen.count(.critical))
                        CountDot(color: .orange, count: screen.count(.warning))
                        CountDot(color: .blue, count: screen.count(.info))
                    }
                    .font(.caption)
                }
                .tag(screen.index)
                .accessibilityElement(children: .combine)
            }
            .frame(width: 220)

            Divider()

            if let index = selectedScreen, let screen = report.screens.first(where: { $0.index == index }) {
                ScreenDetail(screen: screen, directory: loaded.directory, severities: severities, highlighted: $highlighted)
                    .id(screen.index)
            } else {
                ContentUnavailableView("Select a screen", systemImage: "iphone")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: Unique

    private var uniqueView: some View {
        let groups = report.groupedIssues.filter { severities.contains($0.representative.severity) }
        return Table(groups) {
            TableColumn("Severity") { g in SeverityBadge(severity: g.representative.severity) }
                .width(80)
            TableColumn("Category") { g in Text(g.representative.category.displayName) }
                .width(min: 140, ideal: 180)
            TableColumn("Element") { g in Text(g.representative.element?.displayName ?? "—").font(.callout.monospaced()) }
                .width(min: 140, ideal: 200)
            TableColumn("Finding") { g in Text(g.representative.message).lineLimit(3) }
            TableColumn("Screens") { g in
                Text(g.screenIndices.map { String($0 + 1) }.joined(separator: ", "))
            }
            .width(80)
        }
    }
}

// MARK: - Components

private struct SummaryBar: View {
    let report: AuditReport
    @Binding var severities: Set<Severity>

    var body: some View {
        HStack(spacing: 16) {
            Stat(title: "Screens", value: report.screens.count, color: .primary)
            Stat(title: "Issues", value: report.allIssues.count, color: .primary)
            Divider().frame(height: 30)
            ForEach(Severity.allCases) { sev in
                Toggle(isOn: Binding(
                    get: { severities.contains(sev) },
                    set: { on in if on { severities.insert(sev) } else { severities.remove(sev) } }
                )) {
                    Stat(title: sev.displayName, value: report.count(sev), color: sev.color)
                }
                .toggleStyle(.button)
                .help("Show/hide \(sev.displayName.lowercased()) issues")
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text("\(report.stats.actionsTaken) taps · \(report.stats.relaunches) relaunches")
                Text(report.stats.stopReason)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .layoutPriority(-1)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }
}

private struct Stat: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)").font(.title2.bold()).foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CountDot: View {
    let color: Color
    let count: Int

    var body: some View {
        if count > 0 {
            HStack(spacing: 3) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text("\(count)")
            }
        }
    }
}

struct SeverityBadge: View {
    let severity: Severity

    var body: some View {
        Text(severity.displayName)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(severity.color, in: Capsule())
            .foregroundStyle(.white)
    }
}

extension Severity {
    var color: Color {
        switch self {
        case .critical: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}

// MARK: - Screen detail

private struct ScreenDetail: View {
    let screen: ScreenResult
    let directory: URL
    let severities: Set<Severity>
    @Binding var highlighted: String?
    /// Which screenshot is shown: nil = Light Mode at the default text size.
    @State private var variant: AuditVariant?

    private var issues: [AuditIssue] { screen.issues.filter { severities.contains($0.severity) } }
    private var variants: [AuditVariant] { AuditVariant.allCases.filter { screen.screenshot(for: $0) != nil } }
    /// Dark Mode keeps the layout, so default findings still line up; large text moves everything.
    private var boxedIssues: [AuditIssue] {
        switch variant {
        case nil: return issues.filter { $0.variant == nil }
        case .dark: return issues.filter { $0.variant != .largeText }
        case .largeText: return issues.filter { $0.variant == .largeText }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 8) {
                if !variants.isEmpty {
                    Picker("Screenshot", selection: $variant) {
                        Text("Default").tag(AuditVariant?.none)
                        ForEach(variants, id: \.self) { Text(verbatim: $0.displayName(.current)).tag(Optional($0)) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                ScreenshotOverlay(screen: screen, directory: directory, variant: variant, issues: boxedIssues, highlighted: highlighted)
                    // The screenshot's natural size is ~1300 pt tall; without a small *ideal* size it stretches the
                    // whole window past the screen. Report a modest ideal size and fill whatever space is given.
                    .frame(minWidth: 0, idealWidth: 260, maxWidth: 260,
                           minHeight: 0, idealHeight: 400, maxHeight: .infinity, alignment: .top)
            }
            .frame(width: 260)
            .padding()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(screen.title).font(.title2.bold())
                    Text(screen.path.isEmpty ? "Launch screen" : screen.path.joined(separator: " → "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    ForEach(screen.auditErrors, id: \.self) { Text($0).foregroundStyle(.red).font(.caption) }
                    if issues.isEmpty {
                        Label("No issues at the selected severities", systemImage: "checkmark.seal")
                            .foregroundStyle(.green)
                            .padding(.top)
                    }
                    ForEach(issues) { issue in
                        IssueCard(issue: issue, isHighlighted: highlighted == issue.id)
                            .onHover { inside in highlighted = inside ? issue.id : nil }
                            .onTapGesture { highlighted = highlighted == issue.id ? nil : issue.id }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 240, maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ScreenshotOverlay: View {
    let screen: ScreenResult
    let directory: URL
    var variant: AuditVariant?
    let issues: [AuditIssue]
    let highlighted: String?

    var body: some View {
        let size = CGSize(width: max(screen.screenSize.width, 1), height: max(screen.screenSize.height, 1))
        ZStack {
            if let file = screen.screenshot(for: variant), let image = NSImage(contentsOf: directory.appendingPathComponent(file)) {
                Image(nsImage: image).resizable()
            } else {
                Rectangle().fill(.quaternary).overlay(Text("No screenshot").foregroundStyle(.secondary))
            }
            GeometryReader { geo in
                let sx = geo.size.width / size.width
                let sy = geo.size.height / size.height
                ForEach(issues) { issue in
                    if let f = issue.element?.frame, !f.isEmpty {
                        let isOn = highlighted == issue.id
                        RoundedRectangle(cornerRadius: 3)
                            .stroke(issue.severity.color, style: StrokeStyle(lineWidth: isOn ? 3 : 1.5, dash: issue.severity == .info ? [4, 3] : []))
                            .background(isOn ? Color.yellow.opacity(0.25) : .clear)
                            .frame(width: f.width * sx, height: f.height * sy)
                            .position(x: f.midX * sx, y: f.midY * sy)
                    }
                }
            }
        }
        .aspectRatio(size, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.separator))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screenshot of \(screen.title) with \(issues.count) highlighted issues")
    }
}

private struct IssueCard: View {
    let issue: AuditIssue
    let isHighlighted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SeverityBadge(severity: issue.severity)
                Text(verbatim: issue.category.displayName(.current)).font(.headline)
                if let variant = issue.variant {
                    Text(verbatim: variant.displayName(.current))
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 6)
                        .overlay(Capsule().stroke(.blue))
                }
                Spacer()
                Text(issue.source == .apple ? "Xcode audit" : "A11y Auditor rule")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: issue.explanation(.current)).textSelection(.enabled)
            if let el = issue.element {
                Text(verbatim: "\(el.readableName(.current)) · \(Int(el.frame.width))×\(Int(el.frame.height)) pt")
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let detail = issue.detail, !detail.isEmpty, detail != issue.message {
                DisclosureGroup("Details") { Text(detail).font(.callout).textSelection(.enabled) }
            }
            Label { Text(verbatim: issue.category.remediation(.current)) } icon: { Image(systemName: "lightbulb") }
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(issue.category.guideline).font(.caption).foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isHighlighted ? issue.severity.color : .clear, lineWidth: 2)
        )
        .accessibilityElement(children: .combine)
    }
}


/// Explains, in plain words, why a crawl ended early and what to do next.
private struct CrawlNotesBanner: View {
    let report: AuditReport
    @State private var showDetails = false

    /// Nothing was tapped on the first screen: usually onboarding, splash or login.
    private var stuckOnFirstScreen: Bool { report.stats.actionsTaken == 0 && report.screens.count <= 1 }

    var body: some View {
        if stuckOnFirstScreen || !report.notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if stuckOnFirstScreen {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("The audit stopped on the first screen").font(.body.weight(.semibold))
                            Text("No buttons to tap were found there. If it's onboarding, a splash or a login screen, add a launch argument that skips it under Step 4 › Advanced settings › Launch arguments, then run again.")
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
                if !report.notes.isEmpty {
                    DisclosureGroup(isExpanded: $showDetails) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(report.notes, id: \.self) {
                                Text(verbatim: "• " + $0)
                                        .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Text("Crawler notes (\(report.notes.count))")
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.08))
            Divider()
        }
    }
}
