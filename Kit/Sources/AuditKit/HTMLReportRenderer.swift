import Foundation

/// Self-contained HTML report. Screenshots are referenced relatively (`screens/…png`),
/// so keep report.html next to the `screens/` folder — or set `embedScreenshotsFrom` to inline them.
public struct HTMLReportRenderer {
    /// When set, screenshots are read from this directory and embedded as data URIs (single portable file).
    public var embedScreenshotsFrom: URL?

    public init(embedScreenshotsFrom: URL? = nil) {
        self.embedScreenshotsFrom = embedScreenshotsFrom
    }

    public func render(_ report: AuditReport) -> String {
        let groups = report.groupedIssues
        let total = report.allIssues.count
        let duration = Self.duration(report.stats.durationSeconds)
        let date = Self.dateFormatter.string(from: report.startedAt)

        var html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Accessibility audit — \(esc(report.bundleID))</title>
        <style>\(Self.css)</style>
        </head>
        <body>
        <header>
          <div>
            <h1>Accessibility audit</h1>
            <p class="meta"><code>\(esc(report.bundleID))</code> · \(esc(report.deviceName ?? "Simulator")) · \(esc(report.osVersion ?? "")) · \(esc(date)) · \(esc(duration))</p>
          </div>
        </header>
        <main>
        <section class="tiles">
          \(tile("Screens", report.screens.count, "neutral"))
          \(tile("Issues", total, "neutral"))
          \(tile("Critical", report.count(.critical), "critical"))
          \(tile("Warning", report.count(.warning), "warning"))
          \(tile("Info", report.count(.info), "info"))
        </section>

        <nav class="filters" aria-label="Filter by severity">
          <span>Show:</span>
          <label><input type="checkbox" data-sev="critical" checked> Critical</label>
          <label><input type="checkbox" data-sev="warning" checked> Warning</label>
          <label><input type="checkbox" data-sev="info" checked> Info</label>
        </nav>

        """

        // By category
        html += "<section><h2>By category</h2><table><thead><tr><th>Category</th><th>Count</th><th>Guideline</th><th>How to fix</th></tr></thead><tbody>"
        for (cat, count) in report.countsByCategory {
            html += "<tr class=\"sev-\(cat.defaultSeverity.rawValue)\"><td>\(badge(cat.defaultSeverity)) \(esc(cat.displayName))</td><td class=\"num\">\(count)</td><td>\(esc(cat.guideline))</td><td>\(esc(cat.remediation))</td></tr>"
        }
        if report.countsByCategory.isEmpty {
            html += "<tr><td colspan=\"4\">No issues found 🎉</td></tr>"
        }
        html += "</tbody></table></section>"

        // Grouped
        if !groups.isEmpty {
            html += "<section><h2>Unique issues <small>(\(groups.count), same element across screens counted once)</small></h2><table><thead><tr><th>Severity</th><th>Category</th><th>Element</th><th>Finding</th><th>Screens</th></tr></thead><tbody>"
            for g in groups {
                let i = g.representative
                let screens = g.screenIndices.map { "<a href=\"#screen-\($0)\">\($0 + 1)</a>" }.joined(separator: ", ")
                html += "<tr class=\"sev-\(i.severity.rawValue)\"><td>\(badge(i.severity))</td><td>\(esc(i.category.displayName))</td><td><code>\(esc(i.element?.displayName ?? "—"))</code></td><td>\(esc(i.message))\(sourceTag(i))</td><td>\(screens)</td></tr>"
            }
            html += "</tbody></table></section>"
        }

        // Screens
        html += "<section><h2>Screens</h2>"
        for screen in report.screens {
            html += screenSection(screen)
        }
        html += "</section>"

        if !report.notes.isEmpty {
            html += "<section><h2>Crawler notes</h2><ul class=\"notes\">"
            for n in report.notes { html += "<li>\(esc(n))</li>" }
            html += "</ul></section>"
        }

        html += """
        <section class="footer">
          <p>\(report.stats.actionsTaken) actions · \(report.stats.relaunches) relaunches · stopped because: \(esc(report.stats.stopReason))</p>
          <p>Automated checks find a subset of problems. Always confirm with VoiceOver, Voice Control and large text on a device.</p>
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
        for issue in s.issues {
            guard let f = issue.element?.frame, !f.isEmpty else { continue }
            let left = pct(f.x / w), top = pct(f.y / h), bw = pct(f.width / w), bh = pct(f.height / h)
            boxes += "<div class=\"box sev-\(issue.severity.rawValue)\" data-issue=\"\(esc(issue.id))\" style=\"left:\(left)%;top:\(top)%;width:\(bw)%;height:\(bh)%\" title=\"\(esc(issue.category.displayName))\"></div>"
        }

        var shot = "<div class=\"noshot\">No screenshot</div>"
        if let file = s.screenshotFile {
            shot = "<img src=\"\(esc(imageSource(file)))\" alt=\"Screenshot of \(esc(s.title))\">"
        }

        var list = ""
        for issue in s.issues {
            var elementHTML = ""
            if let el = issue.element {
                elementHTML = "<div class=\"el\"><code>\(esc(el.displayName))</code> <span class=\"dim\">\(Int(el.frame.width))×\(Int(el.frame.height)) pt</span></div>"
            }
            var detailHTML = ""
            if let detail = issue.detail, !detail.isEmpty, detail != issue.message {
                detailHTML = "<details><summary>Details</summary><p>\(esc(detail))</p></details>"
            }
            list += """
            <li class="issue sev-\(issue.severity.rawValue)" data-issue="\(esc(issue.id))" tabindex="0">
              <div class="row">\(badge(issue.severity)) <strong>\(esc(issue.category.displayName))</strong>\(sourceTag(issue))</div>
              <div>\(esc(issue.message))</div>
              \(elementHTML)
              \(detailHTML)
              <div class="fix">💡 \(esc(issue.category.remediation))</div>
            </li>
            """
        }
        if s.issues.isEmpty { list = "<li class=\"ok\">No issues on this screen.</li>" }

        let path = s.path.isEmpty ? "Launch screen" : s.path.map { esc($0) }.joined(separator: " → ")
        let errors = s.auditErrors.isEmpty ? "" : "<p class=\"err\">\(s.auditErrors.map { esc($0) }.joined(separator: "<br>"))</p>"

        return """
        <article class="screen" id="screen-\(s.index)">
          <h3>\(s.index + 1). \(esc(s.title)) <small>\(s.count(.critical)) critical · \(s.count(.warning)) warning · \(s.count(.info)) info</small></h3>
          <p class="path">\(path)</p>
          \(errors)
          <div class="cols">
            <div class="shot" style="aspect-ratio:\(w)/\(h)">\(shot)\(boxes)</div>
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
        "<span class=\"badge \(s.rawValue)\">\(s.displayName)</span>"
    }

    private func sourceTag(_ i: AuditIssue) -> String {
        " <span class=\"src\">\(i.source == .apple ? "Xcode audit" : "A11y Auditor rule")</span>"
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
