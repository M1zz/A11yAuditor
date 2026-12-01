import Foundation

/// GitHub-flavored Markdown summary — paste into a PR, issue or CI job summary.
public struct MarkdownReportRenderer {
    public var maxGroups: Int
    public var language: ReportLanguage

    public init(maxGroups: Int = 50, language: ReportLanguage = .current) {
        self.maxGroups = maxGroups
        self.language = language
    }

    public func render(_ report: AuditReport) -> String {
        var md = "# Accessibility audit — `\(report.bundleID)`\n\n"
        md += "\(report.deviceName ?? "Simulator") · \(report.osVersion ?? "") · \(report.screens.count) screens · \(HTMLReportRenderer.duration(report.stats.durationSeconds))\n\n"
        md += "| 🔴 Critical | 🟠 Warning | 🔵 Info | Total |\n|---:|---:|---:|---:|\n"
        md += "| \(report.count(.critical)) | \(report.count(.warning)) | \(report.count(.info)) | \(report.allIssues.count) |\n\n"

        let l = language
        let checklist = Checklist.evaluate(report, language: l)
        let good = checklist.filter { $0.status == .pass || $0.status == .likelyPass }
        let bad = checklist.filter { $0.status == .fail }
        md += "## \(l.pick("What's done well", "잘된 부분"))\n\n"
        md += good.isEmpty ? "\(l.pick("Nothing could be confirmed as good yet.", "아직 잘됨으로 확인된 항목이 없어요."))\n" : good.map { "- \($0.item.title(l)) \($0.summary)\n" }.joined()
        md += "\n## \(l.pick("What needs work", "미비한 부분"))\n\n"
        md += bad.isEmpty ? "\(l.pick("The automated checks found no problems.", "자동 검사에서 찾은 문제가 없어요."))\n" : bad.map { "- \($0.item.title(l)) \($0.summary)\n" }.joined()
        md += "\n## \(l.pick("Checklist", "체크리스트"))\n\n"
        for section in ChecklistSection.allCases {
            md += "### \(section.title(l))\n\n| | \(l.pick("Item", "항목")) | \(l.pick("Result", "결과")) |\n|---|---|---|\n"
            for r in checklist.results(in: section) {
                md += "| \(r.status.symbol) \(r.status.title(l)) | \(cell(r.item.title(l))) | \(cell(r.summary)) |\n"
            }
            md += "\n"
        }

        if !report.countsByCategory.isEmpty {
            md += "## By category\n\n| Category | Count | Guideline |\n|---|---:|---|\n"
            for (cat, count) in report.countsByCategory {
                md += "| \(icon(cat.defaultSeverity)) \(cat.displayName) | \(count) | \(cat.guideline) |\n"
            }
            md += "\n"
        }

        let groups = report.groupedIssues
        if !groups.isEmpty {
            md += "## Unique issues\n\n| | Category | Element | Finding | Screens |\n|---|---|---|---|---|\n"
            for g in groups.prefix(maxGroups) {
                let i = g.representative
                let screens = g.screenIndices.map { String($0 + 1) }.joined(separator: ", ")
                md += "| \(icon(i.severity)) | \(i.category.displayName) | `\(cell(i.element?.displayName ?? "—"))` | \(cell(i.message)) | \(screens) |\n"
            }
            if groups.count > maxGroups { md += "\n_…and \(groups.count - maxGroups) more. See report.html._\n" }
            md += "\n"
        }

        md += "## Screens\n\n"
        for s in report.screens {
            md += "\(s.index + 1). **\(cell(s.title))** — \(s.count(.critical))/\(s.count(.warning))/\(s.count(.info))"
            if !s.path.isEmpty { md += " · _\(cell(s.path.joined(separator: " → ")))_" }
            md += "\n"
        }
        return md
    }

    private func icon(_ s: Severity) -> String {
        switch s {
        case .critical: return "🔴"
        case .warning: return "🟠"
        case .info: return "🔵"
        }
    }

    private func cell(_ s: String) -> String {
        s.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
    }
}
