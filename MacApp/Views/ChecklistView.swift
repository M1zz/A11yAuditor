import AuditKit
import SwiftUI

/// The review checklist: what is done well, what needs work, and what a person still has to check.
/// Item texts come from AuditKit (shared with the HTML and Markdown reports), so they are shown verbatim.
struct ChecklistView: View {
    let report: AuditReport
    let showScreen: (Int) -> Void

    private let language = ReportLanguage.current
    private var results: [ChecklistResult] { Checklist.evaluate(report, language: language) }

    var body: some View {
        let results = results
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 16) {
                    VerdictCard(
                        title: "What's done well", color: .green, language: language,
                        results: results.filter { $0.status == .pass || $0.status == .likelyPass },
                        empty: "Nothing could be confirmed as good yet."
                    )
                    VerdictCard(
                        title: "What needs work", color: .red, language: language,
                        results: results.filter { $0.status == .fail }.sorted { $0.evidence.count > $1.evidence.count },
                        empty: "The automated checks found no problems."
                    )
                }
                ForEach(ChecklistSection.allCases) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: section.title(language)).font(.title2.bold())
                        ForEach(results.results(in: section)) { result in
                            ChecklistRow(result: result, language: language, showScreen: showScreen)
                        }
                    }
                }
                Text("Automated checks find a subset of problems. Items marked “Check by hand” and “No problems found” still need a person with VoiceOver and large text on a device.")
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct VerdictCard: View {
    let title: LocalizedStringKey
    let color: Color
    let language: ReportLanguage
    let results: [ChecklistResult]
    let empty: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.title2.bold())
                Spacer()
                Text(verbatim: "\(results.count)").font(.title2.bold()).foregroundStyle(color)
            }
            if results.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            }
            ForEach(results) { result in
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: result.item.title(language))
                    Text(verbatim: result.summary).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14).fill(color).frame(height: 5)
        }
    }
}

private struct ChecklistRow: View {
    let result: ChecklistResult
    let language: ReportLanguage
    let showScreen: (Int) -> Void
    @State private var isExpanded: Bool

    init(result: ChecklistResult, language: ReportLanguage, showScreen: @escaping (Int) -> Void) {
        self.result = result
        self.language = language
        self.showScreen = showScreen
        _isExpanded = State(initialValue: result.status == .fail)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: result.item.guide(language)).foregroundStyle(.secondary)
                ForEach(result.evidence.prefix(12)) { evidence in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Button { showScreen(evidence.screenIndex) } label: {
                            Text("Screen \(evidence.screenIndex + 1)")
                        }
                        .help(Text(verbatim: evidence.screenTitle))
                        VStack(alignment: .leading, spacing: 1) {
                            if let element = evidence.issue.element {
                                Text(verbatim: element.displayName).font(.body.monospaced())
                            }
                            Text(verbatim: evidence.issue.message).foregroundStyle(.secondary)
                            if let variant = evidence.issue.variant {
                                Text(verbatim: variant.displayName(language)).foregroundStyle(.blue)
                            }
                        }
                        .textSelection(.enabled)
                    }
                }
                if result.evidence.count > 12 {
                    Text("…and \(result.evidence.count - 12) more. See the By screen tab.").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 8)
            .padding(.vertical, 6)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                StatusPill(status: result.status, language: language)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: result.item.title(language)).font(.body.weight(.semibold))
                    Text(verbatim: result.summary).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.vertical, 4)
        Divider()
    }
}

struct StatusPill: View {
    let status: ChecklistStatus
    let language: ReportLanguage

    var body: some View {
        Label {
            Text(verbatim: status.title(language)).font(.body.weight(.semibold))
        } icon: {
            Image(systemName: status.systemImage)
        }
        .foregroundStyle(status.color)
        .frame(width: 120, alignment: .leading)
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
        case .manual: return "eye"
        case .notChecked: return "minus.circle"
        }
    }
}
