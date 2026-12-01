import Foundation

// Reader-facing wording for findings: what the element is, what is wrong, in the report's language.

extension ElementInfo {
    /// The kind of element in everyday words ("Text", "Button"), so a quoted label isn't mistaken for a message.
    public func kindName(_ l: ReportLanguage) -> String {
        switch type {
        case "staticText", "textView": return l.pick("Text", "글자")
        case "button", "menuButton", "popUpButton", "toolbarButton", "radioButton", "checkBox": return l.pick("Button", "버튼")
        case "link": return l.pick("Link", "링크")
        case "image", "icon": return l.pick("Image", "이미지")
        case "textField", "secureTextField", "searchField": return l.pick("Text field", "입력란")
        case "switch", "toggle": return l.pick("Switch", "스위치")
        case "slider": return l.pick("Slider", "슬라이더")
        case "stepper": return l.pick("Stepper", "스테퍼")
        case "cell": return l.pick("Row", "목록 줄")
        case "tab": return l.pick("Tab", "탭")
        case "segmentedControl": return l.pick("Segmented control", "선택 막대")
        default: return l.pick("Element", "요소")
        }
    }

    /// "Text “No shortcuts yet”": the kind, then the words on screen (or the identifier when there are none).
    public func readableName(_ l: ReportLanguage) -> String {
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return "\(kindName(l)) “\(text)”" }
        if !identifier.isEmpty { return "\(kindName(l)) #\(identifier)" }
        return l.pick("\(kindName(l)) without a name", "이름 없는 \(kindName(l))")
    }
}

extension AuditIssue {
    /// What is wrong, as a sentence. English keeps the original message; Korean rewrites it from the category.
    public func explanation(_ l: ReportLanguage) -> String {
        guard l == .ko else { return message }
        let size = element.map { "\(Int($0.frame.width.rounded()))×\(Int($0.frame.height.rounded())) pt" } ?? ""
        switch category {
        case .contrast:
            let nearly = message.localizedCaseInsensitiveContains("nearly")
            return nearly ? "글자와 배경의 색 차이가 기준에 조금 못 미쳐요. 흐리게 보여서 읽기 힘들 수 있어요."
                          : "글자와 배경의 색 차이가 기준에 못 미쳐요. 읽기 힘들어요."
        case .hitRegion:
            return size.isEmpty ? "누르는 영역이 너무 작아요." : "누르는 영역이 \(size)로, 최소 크기(44×44 pt)보다 작아요."
        case .elementDescription:
            return "보이스오버가 읽어 줄 설명이 없거나 부족해요."
        case .missingLabel:
            return message.contains("placeholder")
                ? "라벨 없이 안내 문구(placeholder)에만 기대고 있어요. 입력을 시작하면 무엇을 적는 칸인지 알 수 없어요."
                : "라벨이 없어요. 보이스오버가 무엇인지 읽어 주지 못해요."
        case .poorLabel:
            return "라벨이 파일 이름이나 코드 이름처럼 보여요. 보이스오버가 그대로 읽어요."
        case .redundantTrait:
            return "라벨에 “버튼” 같은 역할 이름이 들어 있어서 보이스오버가 두 번 읽어요."
        case .ambiguousLabel:
            return "같은 라벨을 쓰는 컨트롤이 여러 개라서, 듣기만 해서는 구분할 수 없어요."
        case .dynamicType:
            return "시스템 글자 크기를 키워도 이 글자는 커지지 않아요."
        case .textClipped:
            return variant == .largeText ? "글자를 가장 크게 하면 글자가 잘려요." : "글자가 잘려서 다 보이지 않아요."
        case .trait:
            return message.localizedCaseInsensitiveContains("duplicates")
                ? "라벨이 역할 이름을 반복해요. 보이스오버가 두 번 읽어요."
                : "역할이나 상태(버튼, 선택됨 등)를 잘못 알리고 있어요."
        case .elementDetection:
            return "화면에는 보이지만 보이스오버 같은 보조 기술이 찾지 못해요."
        case .focusOrder:
            return "보이스오버가 읽는 순서가 화면에 놓인 순서와 어긋나 보여요."
        case .decorativeImage:
            return "이미지가 파일 이름이나 심볼 이름으로 읽혀요."
        case .other:
            return message
        }
    }
}

extension ChecklistResult {
    /// What to do about this item: one fix per kind of problem found, most frequent first.
    public func actions(_ l: ReportLanguage) -> [String] {
        let counts = Dictionary(grouping: evidence, by: \.issue.category).mapValues(\.count)
        return counts.sorted { ($0.value, $0.key.rawValue) > ($1.value, $1.key.rawValue) }.map { $0.key.remediation(l) }
    }
}
