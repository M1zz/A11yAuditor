import XCTest
import AuditModel

/// Re-resolvable reference to an element, recorded from a snapshot so a path can be replayed after relaunch.
struct ElementLocator: CustomStringConvertible {
    let type: XCUIElement.ElementType
    let identifier: String
    let label: String
    /// Index among matches of the chosen predicate (identifier → label → any of this type).
    let index: Int
    let frame: CGRect

    var description: String {
        let name = !label.isEmpty ? "\"\(label)\"" : (!identifier.isEmpty ? "#\(identifier)" : "#\(index)")
        return "Tap \(type.debugName) \(name)"
    }

    var key: String { "\(type.rawValue)|\(identifier)|\(label)|\(index)" }

    func resolve(in app: XCUIApplication) -> XCUIElement {
        let query = app.descendants(matching: type)
        if !identifier.isEmpty {
            return query.matching(NSPredicate(format: "identifier == %@", identifier)).element(boundBy: index)
        }
        if !label.isEmpty {
            return query.matching(NSPredicate(format: "label == %@", label)).element(boundBy: index)
        }
        return query.element(boundBy: index)
    }
}

/// One element flattened out of an XCUIElementSnapshot tree.
struct SnapshotNode {
    let type: XCUIElement.ElementType
    let identifier: String
    let label: String
    let title: String
    let value: String?
    let placeholder: String
    let frame: CGRect
    let isEnabled: Bool
    let ancestors: [XCUIElement.ElementType]
    let locator: ElementLocator
    /// Position in the flattened tree; `parentID` is nil for children of the application.
    let nodeID: Int
    let parentID: Int?

    var isInKeyboard: Bool { type == .keyboard || type == .key || ancestors.contains(.keyboard) }

    var isInSystemBar: Bool {
        let bars: Set<UInt> = [
            XCUIElement.ElementType.navigationBar.rawValue,
            XCUIElement.ElementType.tabBar.rawValue,
            XCUIElement.ElementType.toolbar.rawValue,
            XCUIElement.ElementType.statusBar.rawValue,
        ]
        return bars.contains(type.rawValue) || ancestors.contains { bars.contains($0.rawValue) }
    }

    var inspectable: InspectableElement {
        InspectableElement(
            type: type.debugName,
            role: type.a11yRole,
            label: label,
            identifier: identifier,
            title: title,
            placeholder: placeholder,
            value: value,
            frame: AuditRect(frame),
            isEnabled: isEnabled,
            isInSystemBar: isInSystemBar,
            isInKeyboard: isInKeyboard,
            nodeID: nodeID,
            parentID: parentID
        )
    }
}

enum SnapshotFlattener {
    /// Pre-order walk that also computes locator indices matching XCUIElementQuery ordering.
    static func flatten(_ root: XCUIElementSnapshot) -> [SnapshotNode] {
        var result: [SnapshotNode] = []
        var counters: [String: Int] = [:]

        func visit(_ s: XCUIElementSnapshot, ancestors: [XCUIElement.ElementType], parentID: Int?) {
            let type = s.elementType
            var ownID = parentID
            if type != .application {
                ownID = result.count
                let id = s.identifier
                let label = s.label
                let allKey = "\(type.rawValue)|*"
                let allIndex = counters[allKey, default: 0]
                counters[allKey] = allIndex + 1

                let index: Int
                if !id.isEmpty || !label.isEmpty {
                    let key = !id.isEmpty ? "\(type.rawValue)|id|\(id)" : "\(type.rawValue)|label|\(label)"
                    index = counters[key, default: 0]
                    counters[key] = index + 1
                } else {
                    index = allIndex
                }

                let value: String? = s.value.flatMap { v in
                    let str = String(describing: v)
                    return str.isEmpty ? nil : str
                }
                result.append(SnapshotNode(
                    type: type,
                    identifier: id,
                    label: label,
                    title: s.title,
                    value: value,
                    placeholder: s.placeholderValue ?? "",
                    frame: s.frame,
                    isEnabled: s.isEnabled,
                    ancestors: ancestors,
                    locator: ElementLocator(type: type, identifier: id, label: label, index: index, frame: s.frame),
                    nodeID: result.count,
                    parentID: parentID
                ))
            }
            let next = type == .application ? ancestors : ancestors + [type]
            for child in s.children { visit(child, ancestors: next, parentID: ownID) }
        }

        visit(root, ancestors: [], parentID: nil)
        return result
    }
}

extension AuditRect {
    init(_ r: CGRect) {
        self.init(x: Double(r.origin.x), y: Double(r.origin.y), width: Double(r.size.width), height: Double(r.size.height))
    }
}

extension ElementInfo {
    init(snapshot s: XCUIElementSnapshot) {
        let value: String? = s.value.map { String(describing: $0) }
        self.init(type: s.elementType.debugName, label: s.label, identifier: s.identifier, value: value, frame: AuditRect(s.frame))
    }
}

extension XCUIElement.ElementType {
    var a11yRole: InspectableElement.Role {
        switch self {
        case .button, .link, .switch, .toggle, .slider, .stepper, .segmentedControl, .menuButton,
             .popUpButton, .pickerWheel, .radioButton, .checkBox, .incrementArrow, .decrementArrow,
             .colorWell, .pageIndicator:
            return .control
        case .textField, .secureTextField, .searchField:
            return .textInput
        case .image, .icon:
            return .image
        case .staticText:
            return .text
        default:
            return .container
        }
    }

    var debugName: String {
        switch self {
        case .any: return "any"
        case .other: return "other"
        case .application: return "application"
        case .group: return "group"
        case .window: return "window"
        case .sheet: return "sheet"
        case .alert: return "alert"
        case .dialog: return "dialog"
        case .button: return "button"
        case .radioButton: return "radioButton"
        case .checkBox: return "checkBox"
        case .popUpButton: return "popUpButton"
        case .menuButton: return "menuButton"
        case .toolbarButton: return "toolbarButton"
        case .popover: return "popover"
        case .keyboard: return "keyboard"
        case .key: return "key"
        case .navigationBar: return "navigationBar"
        case .tabBar: return "tabBar"
        case .tabGroup: return "tabGroup"
        case .toolbar: return "toolbar"
        case .statusBar: return "statusBar"
        case .table: return "table"
        case .tableRow: return "tableRow"
        case .collectionView: return "collectionView"
        case .slider: return "slider"
        case .pageIndicator: return "pageIndicator"
        case .progressIndicator: return "progressIndicator"
        case .activityIndicator: return "activityIndicator"
        case .segmentedControl: return "segmentedControl"
        case .picker: return "picker"
        case .pickerWheel: return "pickerWheel"
        case .switch: return "switch"
        case .toggle: return "toggle"
        case .link: return "link"
        case .image: return "image"
        case .icon: return "icon"
        case .searchField: return "searchField"
        case .scrollView: return "scrollView"
        case .staticText: return "staticText"
        case .textField: return "textField"
        case .secureTextField: return "secureTextField"
        case .datePicker: return "datePicker"
        case .textView: return "textView"
        case .menu: return "menu"
        case .menuItem: return "menuItem"
        case .map: return "map"
        case .webView: return "webView"
        case .cell: return "cell"
        case .stepper: return "stepper"
        case .tab: return "tab"
        default: return "element(\(rawValue))"
        }
    }
}
