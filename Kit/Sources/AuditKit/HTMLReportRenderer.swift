import Foundation

/// Self-contained HTML report. Screenshots are referenced relatively (`screens/…png`),
/// so keep report.html next to the `screens/` folder — or set `embedScreenshotsFrom` to inline them.
public struct HTMLReportRenderer {
    /// When set, screenshots are read from this directory and embedded as data URIs (single portable file).
    public var embedScreenshotsFrom: URL?
    public var language: ReportLanguage

    public init(embedScreenshotsFrom: URL? = nil, language: ReportLanguage = .current) {
        self.embedScreenshotsFrom = embedScreenshotsFrom
        self.language = language
    }

    private func t(_ en: String, _ ko: String) -> String { language.pick(en, ko) }

    public func render(_ report: AuditReport) -> String {
        let groups = report.groupedIssues
        let total = report.allIssues.count
        let duration = Self.duration(report.stats.durationSeconds)
        let date = Self.dateFormatter.string(from: report.startedAt)
        let checklist = Checklist.evaluate(report, language: language)

        var html = """
        <!DOCTYPE html>
        <html lang="\(language.rawValue)">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(t("Accessibility review", "접근성 검토")) — \(esc(report.bundleID))</title>
        <style>\(Self.css)</style>
        </head>
        <body>
        <header>
          <div>
            <h1>\(t("Accessibility review", "접근성 검토"))</h1>
            <p class="meta"><code>\(esc(report.bundleID))</code> · \(esc(report.deviceName ?? "Simulator")) · \(esc(report.osVersion ?? "")) · \(esc(date)) · \(esc(duration))</p>
          </div>
        </header>
        <main>
        <section class="tiles">
          \(tile(ChecklistStatus.pass.title(language), checklist.count(.pass) + checklist.count(.likelyPass), "good"))
          \(tile(ChecklistStatus.fail.title(language), checklist.count(.fail), "critical"))
          \(tile(ChecklistStatus.manual.title(language), checklist.count(.manual), "info"))
          \(tile(t("Screens", "검사한 화면"), report.screens.count, "neutral"))
          \(tile(t("Issues", "찾은 문제"), total, "neutral"))
        </section>
        \(checklistSection(checklist, report: report))

        <h2>\(t("All findings", "찾은 문제 전체"))</h2>
        <nav class="filters" aria-label="\(t("Filter by severity", "심각도로 거르기"))">
          <span>\(t("Show:", "보기:"))</span>
          <label><input type="checkbox" data-sev="critical" checked> \(Severity.critical.displayName(language))</label>
          <label><input type="checkbox" data-sev="warning" checked> \(Severity.warning.displayName(language))</label>
          <label><input type="checkbox" data-sev="info" checked> \(Severity.info.displayName(language))</label>
        </nav>

        """

        // By category
        html += "<section><h3>\(t("By category", "종류별"))</h3><table><thead><tr><th>\(t("Category", "종류"))</th><th>\(t("Count", "개수"))</th><th>\(t("Guideline", "기준"))</th><th>\(t("How to fix", "고치는 방법"))</th></tr></thead><tbody>"
        for (cat, count) in report.countsByCategory {
            html += "<tr class=\"sev-\(cat.defaultSeverity.rawValue)\"><td>\(badge(cat.defaultSeverity)) \(esc(cat.displayName(language)))</td><td class=\"num\">\(count)</td><td>\(esc(cat.guideline))</td><td>\(esc(cat.remediation(language)))</td></tr>"
        }
        if report.countsByCategory.isEmpty {
            html += "<tr><td colspan=\"4\">\(t("No issues found", "찾은 문제가 없어요"))</td></tr>"
        }
        html += "</tbody></table></section>"

        // Grouped
        if !groups.isEmpty {
            html += "<section><h3>\(t("Unique issues", "중복 없이 보기")) <small>(\(groups.count), \(t("same element across screens counted once", "여러 화면의 같은 요소는 한 번만 셈")))</small></h3><table><thead><tr><th>\(t("Severity", "심각도"))</th><th>\(t("Category", "종류"))</th><th>\(t("Element", "요소"))</th><th>\(t("Finding", "내용"))</th><th>\(t("Screens", "화면"))</th></tr></thead><tbody>"
            for g in groups {
                let i = g.representative
                let screens = g.screenIndices.map { "<a href=\"#screen-\($0)\">\($0 + 1)</a>" }.joined(separator: ", ")
                html += "<tr class=\"sev-\(i.severity.rawValue)\"><td>\(badge(i.severity))</td><td>\(esc(i.category.displayName(language)))</td><td><code>\(esc(i.element?.displayName ?? "—"))</code></td><td>\(esc(i.message))\(variantTag(i))\(sourceTag(i))</td><td>\(screens)</td></tr>"
            }
            html += "</tbody></table></section>"
        }

        // Screens
        html += "<section><h2>\(t("Screens", "화면별"))</h2>"
        for screen in report.screens {
            html += screenSection(screen)
        }
        html += "</section>"

        if !report.notes.isEmpty {
            html += "<section><h2>\(t("Crawler notes", "크롤러 메모"))</h2><ul class=\"notes\">"
            for n in report.notes { html += "<li>\(esc(n))</li>" }
            html += "</ul></section>"
        }

        html += """
        <section class="footer">
          <p>\(report.stats.actionsTaken) actions · \(report.stats.relaunches) relaunches · stopped because: \(esc(report.stats.stopReason))</p>
          <p>\(t("Automated checks find a subset of problems. Items marked “Check by hand” and “No problems found” still need a person with VoiceOver, Voice Control and large text on a device.", "자동 검사는 문제의 일부만 찾아요. “직접 확인”과 “문제 없음”으로 표시된 항목은 기기에서 보이스오버, 음성 명령, 큰 글자로 사람이 확인해야 해요."))</p>
        </section>
        </main>
        <script>\(Self.script)</script>
        </body>
        </html>
        """
        return html
    }

    // MARK: - Pieces

    private func screenSection(_ s: ScreenResult) -> String {
        let w = max(s.screenSize.width, 1), h = max(s.screenSize.height, 1)
        var boxes = ""
        // Frames from the large-text pass belong to a different layout, so they get no box on this screenshot.
        for issue in s.issues where issue.variant != .largeText {
            guard let f = issue.element?.frame, !f.isEmpty else { continue }
            let left = pct(f.x / w), top = pct(f.y / h), bw = pct(f.width / w), bh = pct(f.height / h)
            boxes += "<div class=\"box sev-\(issue.severity.rawValue)\" data-issue=\"\(esc(issue.id))\" style=\"left:\(left)%;top:\(top)%;width:\(bw)%;height:\(bh)%\" title=\"\(esc(issue.category.displayName(language)))\"></div>"
        }

        var shot = "<div class=\"noshot\">No screenshot</div>"
        if let file = s.screenshotFile {
            shot = "<img src=\"\(esc(imageSource(file)))\" alt=\"\(t("Screenshot of", "스크린샷:")) \(esc(s.title))\">"
        }
        var variantShots = ""
        for variant in AuditVariant.allCases {
            guard let file = s.screenshot(for: variant) else { continue }
            variantShots += "<figure><img src=\"\(esc(imageSource(file)))\" alt=\"\(esc(variant.displayName(language))): \(esc(s.title))\" loading=\"lazy\"><figcaption>\(esc(variant.displayName(language)))</figcaption></figure>"
        }
        if !variantShots.isEmpty { variantShots = "<div class=\"variants\">\(variantShots)</div>" }

        var list = ""
        for issue in s.issues {
            var elementHTML = ""
            if let el = issue.element {
                elementHTML = "<div class=\"el\"><code>\(esc(el.displayName))</code> <span class=\"dim\">\(Int(el.frame.width))×\(Int(el.frame.height)) pt</span></div>"
            }
            var detailHTML = ""
            if let detail = issue.detail, !detail.isEmpty, detail != issue.message {
                detailHTML = "<details><summary>\(t("Details", "자세히"))</summary><p>\(esc(detail))</p></details>"
            }
            list += """
            <li class="issue sev-\(issue.severity.rawValue)" data-issue="\(esc(issue.id))" tabindex="0">
              <div class="row">\(badge(issue.severity)) <strong>\(esc(issue.category.displayName(language)))</strong>\(variantTag(issue))\(sourceTag(issue))</div>
              <div>\(esc(issue.explanation(language)))</div>
              \(elementHTML)
              \(detailHTML)
              <div class="fix">💡 \(esc(issue.category.remediation(language)))</div>
            </li>
            """
        }
        if s.issues.isEmpty { list = "<li class=\"ok\">\(t("No issues on this screen.", "이 화면에는 문제가 없어요."))</li>" }

        let path = s.path.isEmpty ? t("Launch screen", "첫 화면") : s.path.map { esc($0) }.joined(separator: " → ")
        let errors = s.auditErrors.isEmpty ? "" : "<p class=\"err\">\(s.auditErrors.map { esc($0) }.joined(separator: "<br>"))</p>"

        return """
        <article class="screen" id="screen-\(s.index)">
          <h3>\(s.index + 1). \(esc(s.title)) <small>\(Severity.critical.displayName(language)) \(s.count(.critical)) · \(Severity.warning.displayName(language)) \(s.count(.warning)) · \(Severity.info.displayName(language)) \(s.count(.info))</small></h3>
          <p class="path">\(path)</p>
          \(errors)
          <div class="cols">
            <div><div class="shot" style="aspect-ratio:\(w)/\(h)">\(shot)\(boxes)</div>\(variantShots)</div>
            <ul class="issues">\(list)</ul>
          </div>
        </article>
        """
    }

    private func imageSource(_ relative: String) -> String {
        guard let base = embedScreenshotsFrom,
              let data = try? Data(contentsOf: base.appendingPathComponent(relative)) else { return relative }
        return "data:image/png;base64,\(data.base64EncodedString())"
    }

    private func tile(_ title: String, _ value: Int, _ kind: String) -> String {
        "<div class=\"tile \(kind)\"><div class=\"v\">\(value)</div><div class=\"t\">\(title)</div></div>"
    }

    private func badge(_ s: Severity) -> String {
        "<span class=\"badge \(s.rawValue)\">\(s.displayName(language))</span>"
    }

    private func sourceTag(_ i: AuditIssue) -> String {
        " <span class=\"src\">\(i.source == .apple ? t("Xcode audit", "Xcode 검사") : t("A11y Auditor rule", "A11y Auditor 규칙"))</span>"
    }

    private func variantTag(_ i: AuditIssue) -> String {
        guard let v = i.variant else { return "" }
        return " <span class=\"src var\">\(esc(v.displayName(language)))</span>"
    }

    // MARK: - Checklist

    /// Per screen (and per condition, since each has its own screenshot): the screenshot with a numbered
    /// box around every finding, next to the matching numbered list.
    private func evidenceHTML(_ r: ChecklistResult, report: AuditReport) -> String {
        let maxPerScreen = 12
        var order: [String] = []
        var groups: [String: [ChecklistEvidence]] = [:]
        for e in r.evidence {
            let key = "\(e.screenIndex)|\(e.issue.variant?.rawValue ?? "")"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(e)
        }
        var html = ""
        let actions = r.actions(language)
        if !actions.isEmpty {
            html += "<div class=\"todo\"><strong>\(t("What to do", "이렇게 하세요"))</strong><ul>\(actions.map { "<li>\(esc($0))</li>" }.joined())</ul></div>"
            html += "<p class=\"evhead\">\(t("Where it was found", "어디서 나왔나요"))</p>"
        }
        for key in order {
            guard let all = groups[key], let first = all.first,
                  let screen = report.screens.first(where: { $0.index == first.screenIndex }) else { continue }
            let variant = first.issue.variant
            let items = Array(all.prefix(maxPerScreen))
            let w = max(screen.screenSize.width, 1), h = max(screen.screenSize.height, 1)

            var shot = "<div class=\"noshot\">\(t("No screenshot", "스크린샷 없음"))</div>"
            if let file = screen.screenshot(for: variant) ?? screen.screenshotFile {
                shot = "<img src=\"\(esc(imageSource(file)))\" alt=\"\(t("Screenshot of", "스크린샷:")) \(esc(screen.title))\" loading=\"lazy\">"
            }
            var boxes = "", list = ""
            // Close-ups reuse the screenshot as a CSS background; when screenshots are embedded that would
            // repeat the whole image per finding, so they are left out there.
            let shotFile = embedScreenshotsFrom == nil ? (screen.screenshot(for: variant) ?? screen.screenshotFile) : nil
            for (offset, e) in items.enumerated() {
                let n = offset + 1
                var crop = ""
                if let file = shotFile, let f = e.issue.element?.frame, !f.isEmpty {
                    let pad = 10.0
                    let cx = max(0, f.x - pad), cy = max(0, f.y - pad)
                    let cw = min(w - cx, f.width + pad * 2), ch = min(h - cy, f.height + pad * 2)
                    if cw > 1, ch > 1 {
                        let zoom = min(64 / ch, 320 / cw)
                        let px = w - cw > 0 ? cx / (w - cw) * 100 : 0, py = h - ch > 0 ? cy / (h - ch) * 100 : 0
                        crop = "<div class=\"crop\" style=\"width:\(Int(cw * zoom))px;height:\(Int(ch * zoom))px;background-image:url('\(esc(file))');background-size:\(String(format: "%.2f", w / cw * 100))% \(String(format: "%.2f", h / ch * 100))%;background-position:\(String(format: "%.2f", px))% \(String(format: "%.2f", py))%\"></div>"
                    }
                }
                if let f = e.issue.element?.frame, !f.isEmpty {
                    boxes += "<div class=\"box ev\" style=\"left:\(pct(f.x / w))%;top:\(pct(f.y / h))%;width:\(pct(f.width / w))%;height:\(pct(f.height / h))%\"><span>\(n)</span></div>"
                }
                let name = e.issue.element?.readableName(language) ?? e.issue.category.displayName(language)
                list += "<li><span class=\"n\">\(n)</span><div><strong>\(esc(name))</strong><br><span class=\"dim\">\(esc(e.issue.explanation(language)))</span>\(crop)</div></li>"
            }
            if all.count > items.count {
                list += "<li class=\"dim\">\(t("…and \(all.count - items.count) more on this screen.", "…이 화면에 \(all.count - items.count)개 더 있어요."))</li>"
            }
            let variantNote = variant.map { " <span class=\"src var\">\(esc($0.displayName(language)))</span>" } ?? ""
            html += """
            <div class="evgroup">
              <div class="shot" style="aspect-ratio:\(w)/\(h)">\(shot)\(boxes)</div>
              <div>
                <p class="evtitle"><a href="#screen-\(screen.index)">\(t("Screen", "화면")) \(screen.index + 1) · \(esc(screen.title))</a>\(variantNote)</p>
                <ol class="evlist">\(list)</ol>
              </div>
            </div>
            """
        }
        return html
    }

    private func checklistSection(_ results: [ChecklistResult], report: AuditReport) -> String {
        let good = results.filter { $0.status == .pass || $0.status == .likelyPass }
        let bad = results.filter { $0.status == .fail }.sorted { $0.evidence.count > $1.evidence.count }

        func bullets(_ list: [ChecklistResult], empty: String) -> String {
            if list.isEmpty { return "<p class=\"dim\">\(esc(empty))</p>" }
            return "<ul>" + list.map { r in
                "<li><a href=\"#item-\(r.item.rawValue)\">\(esc(r.item.title(language)))</a> <span class=\"dim\">\(esc(r.summary))</span></li>"
            }.joined() + "</ul>"
        }

        var html = """
        <section class="verdict">
          <div class="card good"><h2>\(t("What's done well", "잘된 부분"))</h2>\(bullets(good, empty: t("Nothing could be confirmed as good yet.", "아직 잘됨으로 확인된 항목이 없어요.")))</div>
          <div class="card bad"><h2>\(t("What needs work", "미비한 부분"))</h2>\(bullets(bad, empty: t("The automated checks found no problems.", "자동 검사에서 찾은 문제가 없어요.")))</div>
        </section>
        <section><h2>\(t("Checklist", "체크리스트"))</h2>
        """
        for section in ChecklistSection.allCases {
            html += "<h3>\(esc(section.title(language)))</h3><ul class=\"checklist\">"
            for r in results.results(in: section) {
                var body = "<p class=\"guide\">\(esc(r.item.guide(language)))</p>"
                body += evidenceHTML(r, report: report)
                html += """
                <li id="item-\(r.item.rawValue)" class="st-\(r.status.rawValue)">
                  <details\(r.status == .fail ? " open" : "")>
                    <summary><span class="status">\(esc(r.status.title(language)))</span> <span class="what">\(esc(r.item.title(language)))</span> <span class="dim">\(esc(r.summary))</span></summary>
                    \(body)
                  </details>
                </li>
                """
            }
            html += "</ul>"
        }
        html += "</section>"
        return html
    }

    private func pct(_ v: Double) -> String { String(format: "%.3f", max(0, min(100, v * 100))) }

    // MARK: - Static

    static func esc(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for c in s {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(c)
            }
        }
        return out
    }

    private func esc(_ s: String) -> String { Self.esc(s) }

    static func duration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return s >= 60 ? "\(s / 60)m \(s % 60)s" : "\(s)s"
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    static let css = """
    :root{--bg:#fff;--fg:#1d1d1f;--dim:#6e6e73;--card:#f5f5f7;--line:#d2d2d7;--crit:#d70015;--warn:#b25000;--info:#0066cc;--ok:#248a3d}
    @media (prefers-color-scheme:dark){:root{--bg:#000;--fg:#f5f5f7;--dim:#a1a1a6;--card:#1c1c1e;--line:#38383a;--crit:#ff6961;--warn:#ffb340;--info:#64d2ff;--ok:#30d158}}
    *{box-sizing:border-box}body{margin:0;font:15px/1.5 -apple-system,BlinkMacSystemFont,"Apple SD Gothic Neo",sans-serif;background:var(--bg);color:var(--fg)}
    header{padding:28px 32px 8px}h1{margin:0;font-size:28px}h2{font-size:20px;margin:32px 0 12px}h2 small,h3 small{color:var(--dim);font-weight:400;font-size:13px;margin-left:6px}
    main{padding:0 32px 48px;max-width:1280px}.meta{color:var(--dim);margin:4px 0 0}code{font:13px ui-monospace,SFMono-Regular,Menlo,monospace}
    .tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:12px;margin-top:16px}
    .tile{background:var(--card);border-radius:14px;padding:14px 16px}.tile .v{font-size:30px;font-weight:700}.tile .t{color:var(--dim)}
    .tile.critical .v{color:var(--crit)}.tile.warning .v{color:var(--warn)}.tile.info .v{color:var(--info)}
    .filters{margin:20px 0 0;display:flex;gap:16px;align-items:center;color:var(--dim)}
    table{width:100%;border-collapse:collapse;font-size:14px}th,td{text-align:left;padding:8px 10px;border-bottom:1px solid var(--line);vertical-align:top}th{color:var(--dim);font-weight:600}.num{text-align:right}
    .badge{display:inline-block;font-size:11px;font-weight:700;padding:1px 7px;border-radius:99px;color:#fff;white-space:nowrap}
    .badge.critical{background:var(--crit)}.badge.warning{background:var(--warn)}.badge.info{background:var(--info)}
    .src{font-size:11px;color:var(--dim);border:1px solid var(--line);border-radius:6px;padding:0 5px;margin-left:4px}
    .screen{background:var(--card);border-radius:18px;padding:18px 20px;margin:16px 0}.screen h3{margin:0}.path{color:var(--dim);font-size:13px;margin:4px 0 12px}
    .cols{display:grid;grid-template-columns:minmax(220px,320px) 1fr;gap:20px}@media(max-width:760px){.cols{grid-template-columns:1fr}}
    .shot{position:relative;width:100%;border-radius:14px;overflow:hidden;border:1px solid var(--line);align-self:start;background:var(--bg)}
    .shot img{position:absolute;inset:0;width:100%;height:100%;object-fit:fill}.noshot{padding:40px;color:var(--dim);text-align:center}
    .box{position:absolute;border:2px solid;border-radius:4px;pointer-events:none;transition:box-shadow .15s}
    .box.sev-critical{border-color:var(--crit)}.box.sev-warning{border-color:var(--warn)}.box.sev-info{border-color:var(--info);border-style:dashed}
    .box.hl{box-shadow:0 0 0 4px rgba(255,214,10,.9);z-index:2}
    .issues{list-style:none;margin:0;padding:0;display:flex;flex-direction:column;gap:10px}
    .issue{background:var(--bg);border-radius:12px;padding:10px 12px;border-left:4px solid var(--line);outline:none}
    .issue.sev-critical{border-left-color:var(--crit)}.issue.sev-warning{border-left-color:var(--warn)}.issue.sev-info{border-left-color:var(--info)}
    .issue:hover,.issue:focus{box-shadow:0 0 0 2px var(--line)}.issue .row{margin-bottom:2px}.el{margin-top:4px}.dim{color:var(--dim);font-size:12px}
    .fix{color:var(--dim);font-size:13px;margin-top:6px}details{font-size:13px;color:var(--dim)}.ok{color:var(--ok)}.err{color:var(--crit);font-size:13px}
    .tile.good .v{color:var(--ok)}
    .verdict{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:16px;margin-top:20px}
    .card{background:var(--card);border-radius:18px;padding:16px 20px;border-top:5px solid var(--line)}.card.good{border-top-color:var(--ok)}.card.bad{border-top-color:var(--crit)}
    .card h2{margin:0 0 8px}.card ul{margin:0;padding-left:20px}.card li{margin:6px 0}
    .checklist{list-style:none;margin:0;padding:0;display:flex;flex-direction:column;gap:10px}
    .checklist>li{background:var(--card);border-radius:12px;padding:12px 16px;border-left:6px solid var(--line)}
    .checklist>li.st-pass,.checklist>li.st-likelyPass{border-left-color:var(--ok)}.checklist>li.st-fail{border-left-color:var(--crit)}.checklist>li.st-manual{border-left-color:var(--info)}
    .checklist summary{cursor:pointer;font-size:16px}.checklist .what{font-weight:600;font-size:17px}
    .status{display:inline-block;min-width:92px;text-align:center;font-size:13px;font-weight:700;padding:2px 8px;border-radius:99px;border:2px solid var(--line);margin-right:6px}
    .st-pass .status{background:var(--ok);border-color:var(--ok);color:#fff}.st-likelyPass .status{border-color:var(--ok);color:var(--ok)}
    .st-fail .status{background:var(--crit);border-color:var(--crit);color:#fff}.st-manual .status{border-color:var(--info);color:var(--info)}.st-notChecked .status{color:var(--dim)}
    .guide{margin:8px 0 4px 104px;color:var(--dim)}.evidence{margin:4px 0 4px 104px;padding-left:18px}.evidence li{margin:4px 0}
    .todo{margin:10px 0 6px 104px;padding:10px 14px;border-radius:10px;background:rgba(255,204,0,.16)}.todo ul{margin:6px 0 0;padding-left:20px}.todo li{margin:4px 0}
    .evhead{margin:14px 0 0 104px;font-weight:700}@media(max-width:760px){.todo,.evhead{margin-left:0}}
    .evgroup{display:grid;grid-template-columns:220px 1fr;gap:18px;margin:14px 0 6px 104px}@media(max-width:760px){.evgroup{grid-template-columns:1fr;margin-left:0}}
    .evtitle{margin:0 0 8px;font-weight:600}.evlist{list-style:none;margin:0;padding:0}.evlist li{display:flex;gap:10px;margin:8px 0;align-items:flex-start}
    .evlist .n,.box.ev span{display:inline-flex;align-items:center;justify-content:center;min-width:22px;height:22px;border-radius:99px;background:var(--crit);color:#fff;font-size:13px;font-weight:700;flex:none}
    .box.ev{border-color:var(--crit);border-width:3px;box-shadow:0 0 0 2px #fff}
    .crop{margin-top:6px;border:2px solid var(--crit);border-radius:6px;background-repeat:no-repeat}.box.ev span{position:absolute;left:-12px;top:-12px;border:1px solid #fff}
    .variants{display:flex;gap:10px;margin-top:10px}.variants figure{margin:0;flex:1}.variants img{width:100%;border-radius:10px;border:1px solid var(--line)}.variants figcaption{font-size:13px;color:var(--dim);text-align:center}
    .src.var{border-color:var(--info);color:var(--info)}
    .notes{color:var(--dim)}.footer{color:var(--dim);font-size:13px;margin-top:40px}.hidden{display:none!important}a{color:var(--info)}
    """

    static let script = """
    document.querySelectorAll('.issue[data-issue]').forEach(function(li){
      var id=li.getAttribute('data-issue');
      function on(v){document.querySelectorAll('.box[data-issue="'+id+'"]').forEach(function(b){b.classList.toggle('hl',v)})}
      li.addEventListener('mouseenter',function(){on(true)});li.addEventListener('mouseleave',function(){on(false)});
      li.addEventListener('focus',function(){on(true)});li.addEventListener('blur',function(){on(false)});
    });
    document.querySelectorAll('.filters input').forEach(function(cb){
      cb.addEventListener('change',function(){
        var sev=cb.getAttribute('data-sev');
        document.querySelectorAll('.sev-'+sev).forEach(function(el){el.classList.toggle('hidden',!cb.checked)});
      });
    });
    """
}
