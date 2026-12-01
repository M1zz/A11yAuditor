import Foundation

/// Language of generated report text (checklist, HTML, Markdown).
public enum ReportLanguage: String, Codable, CaseIterable, Sendable {
    case en
    case ko

    /// Follows the user's preferred language; anything but Korean falls back to English.
    public static var current: ReportLanguage {
        Locale.preferredLanguages.first?.hasPrefix("ko") == true ? .ko : .en
    }

    public func pick(_ en: String, _ ko: String) -> String { self == .ko ? ko : en }
}

public enum ChecklistSection: String, CaseIterable, Identifiable, Sendable {
    case color
    case dynamicType
    case assistive
    case more

    public var id: String { rawValue }

    public func title(_ l: ReportLanguage) -> String {
        switch self {
        case .color: return l.pick("Color and Contrast", "색과 대비")
        case .dynamicType: return l.pick("Dynamic Type", "글자 크기 조절 (Dynamic Type)")
        case .assistive: return l.pick("Assistive Technologies", "보조 기술 (보이스오버 등)")
        case .more: return l.pick("Also checked", "추가로 본 것")
        }
    }
}

public enum ChecklistStatus: String, CaseIterable, Identifiable, Sendable {
    /// Checked automatically, nothing found.
    case pass
    /// The automated part found nothing, but a person should confirm the rest.
    case likelyPass
    /// Problems found.
    case fail
    /// Can't be judged automatically.
    case manual
    /// The check was switched off, or no screen was reached.
    case notChecked

    public var id: String { rawValue }

    public func title(_ l: ReportLanguage) -> String {
        switch self {
        case .pass: return l.pick("Good", "잘됨")
        case .likelyPass: return l.pick("No problems found", "문제 없음")
        case .fail: return l.pick("Needs work", "미비")
        case .manual: return l.pick("Check by hand", "직접 확인")
        case .notChecked: return l.pick("Not checked", "검사 안 함")
        }
    }

    public var symbol: String {
        switch self {
        case .pass: return "✅"
        case .likelyPass: return "☑️"
        case .fail: return "❌"
        case .manual: return "👀"
        case .notChecked: return "➖"
        }
    }
}

/// The review checklist. Titles in English are the checklist's own wording.
public enum ChecklistItem: String, CaseIterable, Identifiable, Sendable {
    // Color and Contrast
    case contrast
    case colorblindPalette
    case colorNotOnly
    case statusNonColor
    case lightDark
    case adaptiveColors
    // Dynamic Type
    case systemTextStyles
    case customFontsScale
    case noTruncation
    case layoutAdapts
    // Assistive Technologies
    case reachable
    case focusOrder
    case labels
    case traits
    case customControls
    case gestureAlternatives
    case decorativeImages
    case grouping
    // Also checked
    case touchTargets

    public var id: String { rawValue }

    public var section: ChecklistSection {
        switch self {
        case .contrast, .colorblindPalette, .colorNotOnly, .statusNonColor, .lightDark, .adaptiveColors: return .color
        case .systemTextStyles, .customFontsScale, .noTruncation, .layoutAdapts: return .dynamicType
        case .reachable, .focusOrder, .labels, .traits, .customControls, .gestureAlternatives, .decorativeImages, .grouping:
            return .assistive
        case .touchTargets: return .more
        }
    }

    public func title(_ l: ReportLanguage) -> String {
        switch self {
        case .contrast: return l.pick("Text and controls have sufficient contrast.", "글자와 컨트롤의 대비가 충분하다.")
        case .colorblindPalette: return l.pick("The color palette is colorblind friendly.", "색 구성이 색각 이상이 있어도 구분된다.")
        case .colorNotOnly: return l.pick("Color is not the only way to communicate meaning.", "색만으로 의미를 전달하지 않는다.")
        case .statusNonColor:
            return l.pick("Status, alerts, selection, and charts use text, icons, labels, shapes or symbols.",
                          "상태, 알림, 선택, 차트에 글자·아이콘·라벨·모양·기호를 함께 쓴다.")
        case .lightDark: return l.pick("Light Mode and Dark Mode are both usable.", "라이트 모드와 다크 모드 모두 쓸 수 있다.")
        case .adaptiveColors:
            return l.pick("Colors adapt across light, dark, and high-contrast appearances.", "색이 라이트, 다크, 고대비 화면에 맞게 바뀐다.")
        case .systemTextStyles: return l.pick("System text styles are used.", "시스템 텍스트 스타일을 쓴다.")
        case .customFontsScale:
            return l.pick("Custom fonts scale relative to an appropriate system text style.", "커스텀 폰트가 알맞은 시스템 텍스트 스타일에 맞춰 커진다.")
        case .noTruncation: return l.pick("Text does not overlap or severely truncate.", "글자가 겹치거나 심하게 잘리지 않는다.")
        case .layoutAdapts: return l.pick("Ensure layout adapts to all dynamic type sizes.", "모든 글자 크기에서 레이아웃이 맞게 바뀐다.")
        case .reachable: return l.pick("All meaningful content is reachable.", "의미 있는 내용에 모두 닿을 수 있다.")
        case .focusOrder: return l.pick("Focus order is logical.", "초점이 논리적인 순서로 움직인다.")
        case .labels:
            return l.pick("Interactive elements have clear, speakable and unique labels.", "누를 수 있는 요소에 분명하고, 읽을 수 있고, 서로 다른 라벨이 있다.")
        case .traits: return l.pick("Elements expose the correct trait and value where needed.", "요소가 알맞은 역할(특성)과 값을 알려 준다.")
        case .customControls: return l.pick("Custom controls are fully accessible.", "커스텀 컨트롤을 보조 기술로 온전히 쓸 수 있다.")
        case .gestureAlternatives: return l.pick("Gesture-only actions have accessible alternatives.", "제스처로만 되는 동작에 대체 수단이 있다.")
        case .decorativeImages: return l.pick("Decorative images are hidden.", "장식 이미지는 숨겨져 있다.")
        case .grouping:
            return l.pick("Related elements are grouped when it improves understanding and navigation.", "관련된 요소는 이해와 이동에 도움이 되게 묶여 있다.")
        case .touchTargets: return l.pick("Touch targets are at least 44×44 pt.", "터치 영역이 44×44 pt 이상이다.")
        }
    }

    /// What the audit did for this item, or how to check it by hand.
    public func guide(_ l: ReportLanguage) -> String {
        switch self {
        case .contrast:
            return l.pick("Xcode's contrast audit ran on every visited screen in Light Mode.",
                          "방문한 모든 화면에서 Xcode의 대비 검사를 라이트 모드로 돌렸어요.")
        case .colorblindPalette:
            return l.pick("Not automated. In the Simulator, turn on Settings › Accessibility › Display & Text Size › Color Filters (or use Sim Daltonism) and check that red/green and blue/yellow pairs can still be told apart.",
                          "자동으로 볼 수 없어요. 시뮬레이터의 설정 › 손쉬운 사용 › 디스플레이 및 텍스트 크기 › 색상 필터를 켜거나 Sim Daltonism을 써서, 빨강·초록과 파랑·노랑 조합이 여전히 구분되는지 보세요.")
        case .colorNotOnly:
            return l.pick("Not automated. Turn on Color Filters › Grayscale and check that errors, required fields, links and states can still be recognized.",
                          "자동으로 볼 수 없어요. 색상 필터 › 흑백을 켜고, 오류·필수 입력·링크·상태를 여전히 알아볼 수 있는지 보세요.")
        case .statusNonColor:
            return l.pick("Not automated. Look at selected tabs, toggles, validation messages, badges and charts: each needs text, an icon or a shape besides color. Settings › Accessibility › Differentiate Without Color helps.",
                          "자동으로 볼 수 없어요. 선택된 탭, 토글, 입력 오류 메시지, 배지, 차트를 보세요. 색 말고도 글자, 아이콘, 모양이 있어야 해요. 설정 › 손쉬운 사용 › 색상 없이 구별을 켜고 보면 도움이 돼요.")
        case .lightDark:
            return l.pick("Each screen was switched to Dark Mode and the contrast audit ran again. Compare the Dark Mode screenshots for missing icons or unreadable areas.",
                          "화면마다 다크 모드로 바꿔 대비 검사를 다시 돌렸어요. 다크 모드 스크린샷에서 안 보이는 아이콘이나 읽기 힘든 곳이 없는지 같이 보세요.")
        case .adaptiveColors:
            return l.pick("Dark Mode is covered by the item above. Increase Contrast isn't automated: turn on Settings › Accessibility › Display & Text Size › Increase Contrast and check that borders and secondary text get stronger.",
                          "다크 모드는 위 항목에서 봤어요. 고대비는 자동으로 볼 수 없어요. 설정 › 손쉬운 사용 › 디스플레이 및 텍스트 크기 › 대비 증가를 켜고, 테두리와 보조 글자가 더 진해지는지 보세요.")
        case .systemTextStyles:
            return l.pick("Xcode's Dynamic Type audit looked for text that does not scale with the system text size.",
                          "Xcode의 Dynamic Type 검사로, 시스템 글자 크기를 따라 커지지 않는 글자를 찾았어요.")
        case .customFontsScale:
            return l.pick("The Dynamic Type audit can't tell custom fonts from system fonts. If the item above lists text that doesn't scale, check whether it uses a custom font without UIFontMetrics / relativeTo:.",
                          "Dynamic Type 검사는 커스텀 폰트와 시스템 폰트를 구분하지 못해요. 위 항목에 안 커지는 글자가 있으면, UIFontMetrics나 relativeTo: 없이 커스텀 폰트를 쓴 곳인지 확인하세요.")
        case .noTruncation:
            return l.pick("Xcode's clipped-text audit ran on every visited screen at the default text size.",
                          "방문한 모든 화면에서 Xcode의 글자 잘림 검사를 기본 글자 크기로 돌렸어요.")
        case .layoutAdapts:
            return l.pick("The app was relaunched at the largest accessibility text size and the clipped-text audit ran again. Sizes in between and overlapping views still need a look: compare the large-text screenshots.",
                          "앱을 가장 큰 접근성 글자 크기로 다시 켜서 글자 잘림 검사를 한 번 더 돌렸어요. 중간 크기와 뷰끼리 겹치는 건 못 봐요. 큰 글자 스크린샷을 같이 보세요.")
        case .reachable:
            return l.pick("Xcode's element-detection audit looked for content assistive technologies can't find. Content drawn in custom views or reached only by scrolling may be missed: swipe through each screen with VoiceOver once.",
                          "Xcode의 요소 탐지 검사로, 보조 기술이 찾지 못하는 내용을 찾았어요. 직접 그린 뷰나 스크롤해야 나오는 내용은 놓칠 수 있어요. 화면마다 보이스오버로 한 번 쓸어 넘겨 보세요.")
        case .focusOrder:
            return l.pick("Estimated from the accessibility tree: elements that come later in the tree but sit higher on screen. Confirm by swiping right through each screen with VoiceOver.",
                          "접근성 트리로 추정했어요. 트리에서는 뒤에 오는데 화면에서는 위에 있는 요소를 찾았어요. 화면마다 보이스오버로 오른쪽으로 쓸어 넘기며 확인하세요.")
        case .labels:
            return l.pick("Checked for missing labels, labels that are file or code names, labels shared by several controls, and labels that repeat the role.",
                          "라벨이 없는 것, 파일·코드 이름인 것, 여러 컨트롤이 같이 쓰는 것, 역할 이름을 반복하는 것을 찾았어요.")
        case .traits:
            return l.pick("Xcode's trait audit looked for elements that announce the wrong role or state.",
                          "Xcode의 특성 검사로, 역할이나 상태를 잘못 알리는 요소를 찾았어요.")
        case .customControls:
            return l.pick("Not automated. For each control you built yourself (custom sliders, pickers, cards that act as buttons), check with VoiceOver that it has a name, a role and a value, and can be operated by double-tap or swipe up/down.",
                          "자동으로 볼 수 없어요. 직접 만든 컨트롤(커스텀 슬라이더, 피커, 버튼처럼 동작하는 카드)마다 보이스오버로 이름·역할·값이 읽히는지, 두 번 탭이나 위아래 쓸기로 조작되는지 확인하세요.")
        case .gestureAlternatives:
            return l.pick("Not automated. List every swipe, long-press, drag and pinch action and check that each is also offered as a button, a menu or an accessibility custom action.",
                          "자동으로 볼 수 없어요. 쓸기, 길게 누르기, 끌기, 핀치로 하는 동작을 모두 적고, 각각 버튼·메뉴·접근성 커스텀 액션으로도 할 수 있는지 확인하세요.")
        case .decorativeImages:
            return l.pick("Looked for images that VoiceOver would read as a file or symbol name. Decorative images that have a wordy label can't be detected: check that VoiceOver doesn't stop on pure decoration.",
                          "보이스오버가 파일 이름이나 심볼 이름으로 읽을 이미지를 찾았어요. 장식인데 말로 된 라벨이 붙은 이미지는 못 찾아요. 보이스오버가 장식에서 멈추지 않는지 확인하세요.")
        case .grouping:
            return l.pick("Not automated. With VoiceOver, check that a row or card reads as one stop (title, value and status together) instead of many small stops.",
                          "자동으로 볼 수 없어요. 보이스오버로 줄이나 카드가 여러 번 끊기지 않고 한 번에(제목, 값, 상태가 함께) 읽히는지 확인하세요.")
        case .touchTargets:
            return l.pick("Not part of the checklist, but measured: controls smaller than the minimum touch size.",
                          "체크리스트에는 없지만 같이 쟀어요. 최소 터치 크기보다 작은 컨트롤을 찾았어요.")
        }
    }

    /// The checklist item a finding counts against.
    public static func item(for issue: AuditIssue) -> ChecklistItem? {
        switch issue.category {
        case .contrast: return issue.variant == .dark ? .lightDark : .contrast
        case .dynamicType: return issue.variant == .largeText ? .layoutAdapts : .systemTextStyles
        case .textClipped: return issue.variant == .largeText ? .layoutAdapts : .noTruncation
        case .elementDetection: return .reachable
        case .focusOrder: return .focusOrder
        case .elementDescription, .missingLabel, .poorLabel, .ambiguousLabel, .redundantTrait: return .labels
        case .trait: return .traits
        case .decorativeImage: return .decorativeImages
        case .hitRegion: return .touchTargets
        case .other: return nil
        }
    }
}

public struct ChecklistEvidence: Hashable, Identifiable, Sendable {
    public var issue: AuditIssue
    public var screenIndex: Int
    public var screenTitle: String
    public var id: String { issue.id }
}

public struct ChecklistResult: Hashable, Identifiable, Sendable {
    public var item: ChecklistItem
    public var status: ChecklistStatus
    /// One line: what was found.
    public var summary: String
    public var evidence: [ChecklistEvidence]
    public var id: String { item.rawValue }

    public var screenIndices: [Int] { Array(Set(evidence.map(\.screenIndex))).sorted() }
}

public enum Checklist {
    public static func evaluate(_ report: AuditReport, language l: ReportLanguage = .current) -> [ChecklistResult] {
        // Reports from before `checksRun` existed ran every Apple audit plus the label and touch rules.
        let ran = Set(report.checksRun ?? CrawlerConfig.allAppleAuditTypes + [CheckName.labels, CheckName.touchTargets])
        let screens = report.screens.count
        let darkScreens = report.screens.filter { $0.wasAudited(.dark) }.count
        let largeScreens = report.screens.filter { $0.wasAudited(.largeText) }.count

        var evidence: [ChecklistItem: [ChecklistEvidence]] = [:]
        for screen in report.screens {
            for issue in screen.issues {
                guard let item = ChecklistItem.item(for: issue) else { continue }
                evidence[item, default: []].append(ChecklistEvidence(issue: issue, screenIndex: screen.index, screenTitle: screen.title))
            }
        }

        func found(_ list: [ChecklistEvidence]) -> String {
            let onScreens = Set(list.map(\.screenIndex)).count
            return l.pick("\(list.count) problem(s) on \(onScreens) screen(s).", "문제 \(list.count)개, 화면 \(onScreens)곳.")
        }
        func clean(_ count: Int, _ condition: String = "") -> String {
            l.pick("No problems on \(count) screen(s)\(condition).", "화면 \(count)곳\(condition)에서 문제 없음.")
        }
        let off = l.pick("This check was switched off for this run.", "이번 검사에서는 이 항목을 껐어요.")
        let noScreens = l.pick("No screen was audited.", "검사한 화면이 없어요.")
        let byHand = l.pick("Can't be judged automatically.", "자동으로 판정할 수 없어요.")

        /// An automated item: fail on findings, otherwise `cleanStatus` when the check actually ran.
        func automated(_ item: ChecklistItem, check: String, covered: Int, cleanStatus: ChecklistStatus, condition: String = "") -> ChecklistResult {
            let list = evidence[item] ?? []
            if !list.isEmpty { return ChecklistResult(item: item, status: .fail, summary: found(list), evidence: list) }
            guard ran.contains(check) else { return ChecklistResult(item: item, status: .notChecked, summary: off, evidence: []) }
            guard covered > 0 else { return ChecklistResult(item: item, status: .notChecked, summary: noScreens, evidence: []) }
            return ChecklistResult(item: item, status: cleanStatus, summary: clean(covered, condition), evidence: [])
        }
        func manual(_ item: ChecklistItem, _ summary: String? = nil) -> ChecklistResult {
            ChecklistResult(item: item, status: .manual, summary: summary ?? byHand, evidence: [])
        }

        return ChecklistItem.allCases.map { item in
            switch item {
            case .contrast:
                return automated(item, check: "contrast", covered: screens, cleanStatus: .pass)
            case .colorblindPalette, .colorNotOnly, .statusNonColor, .customControls, .gestureAlternatives, .grouping:
                return manual(item)
            case .lightDark:
                return automated(item, check: CheckName.dark, covered: darkScreens, cleanStatus: .likelyPass,
                                 condition: l.pick(" in Dark Mode", ", 다크 모드"))
            case .adaptiveColors:
                let dark = evidence[.lightDark] ?? []
                if !dark.isEmpty {
                    return manual(item, l.pick("Dark Mode has contrast problems (see the item above). Increase Contrast must be checked by hand.",
                                               "다크 모드에 대비 문제가 있어요(위 항목). 고대비는 직접 확인해야 해요."))
                }
                return manual(item, l.pick("Increase Contrast must be checked by hand.", "고대비는 직접 확인해야 해요."))
            case .systemTextStyles:
                return automated(item, check: "dynamicType", covered: screens, cleanStatus: .pass)
            case .customFontsScale:
                guard ran.contains("dynamicType"), screens > 0 else {
                    return ChecklistResult(item: item, status: .notChecked, summary: screens > 0 ? off : noScreens, evidence: [])
                }
                let unscaled = evidence[.systemTextStyles] ?? []
                if unscaled.isEmpty {
                    return ChecklistResult(item: item, status: .likelyPass,
                                           summary: l.pick("All text on \(screens) screen(s) scales, custom fonts included.",
                                                           "화면 \(screens)곳의 글자가 모두 커져요. 커스텀 폰트도 포함이에요."),
                                           evidence: [])
                }
                return manual(item, l.pick("\(unscaled.count) text element(s) don't scale. Check whether they use custom fonts.",
                                           "안 커지는 글자가 \(unscaled.count)개 있어요. 커스텀 폰트를 쓴 곳인지 확인하세요."))
            case .noTruncation:
                return automated(item, check: "textClipped", covered: screens, cleanStatus: .pass,
                                 condition: l.pick(" at the default text size", ", 기본 글자 크기"))
            case .layoutAdapts:
                return automated(item, check: CheckName.largeText, covered: largeScreens, cleanStatus: .likelyPass,
                                 condition: l.pick(" at the largest text size", ", 가장 큰 글자 크기"))
            case .reachable:
                return automated(item, check: "elementDetection", covered: screens, cleanStatus: .likelyPass)
            case .focusOrder:
                return automated(item, check: CheckName.focusOrder, covered: screens, cleanStatus: .likelyPass)
            case .labels:
                // Apple's description audit and our own label rules both feed this item; either one is enough to judge.
                let check = ran.contains(CheckName.labels) ? CheckName.labels : "sufficientElementDescription"
                return automated(item, check: check, covered: screens, cleanStatus: .pass)
            case .traits:
                return automated(item, check: "trait", covered: screens, cleanStatus: .pass)
            case .decorativeImages:
                return automated(item, check: CheckName.images, covered: screens, cleanStatus: .likelyPass)
            case .touchTargets:
                let check = ran.contains(CheckName.touchTargets) ? CheckName.touchTargets : "hitRegion"
                return automated(item, check: check, covered: screens, cleanStatus: .pass)
            }
        }
    }
}

extension Array where Element == ChecklistResult {
    public func count(_ status: ChecklistStatus) -> Int { filter { $0.status == status }.count }
    public func results(in section: ChecklistSection) -> [ChecklistResult] { filter { $0.item.section == section } }
}
