import AuditKit
import SwiftUI

/// Plain-language descriptions of each group, so people pick "who" instead of API names.
extension UserGroup {
    var symbol: String {
        switch self {
        case .blind: return "eye.slash"
        case .lowVision: return "textformat.size"
        case .colorVision: return "paintpalette"
        case .motor: return "hand.point.up.left"
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .blind: return "People who can't see the screen"
        case .lowVision: return "People who find text hard to read"
        case .colorVision: return "People who have trouble telling colors apart"
        case .motor: return "People with limited hand movement"
        }
    }

    var who: LocalizedStringResource {
        switch self {
        case .blind: return "They listen to the screen with VoiceOver."
        case .lowVision: return "Low vision, age-related farsightedness, or large text settings."
        case .colorVision: return "Color blindness or color weakness."
        case .motor: return "Hand tremor, large fingers, or using the phone with one hand."
        }
    }

    var checks: LocalizedStringResource {
        switch self {
        case .blind: return "Checks that every button has a name VoiceOver can read, that names are real words, and that no two buttons share a name."
        case .lowVision: return "Checks text contrast, and whether text grows and stays uncut when it's made larger."
        case .colorVision: return "Checks the brightness difference between text and its background."
        case .motor: return "Checks that buttons are big enough to tap with a finger."
        }
    }

    var note: LocalizedStringResource? {
        switch self {
        case .lowVision: return "Makes the audit slower, because text size is changed several times."
        case .colorVision: return "Whether color alone is used to show meaning has to be checked by hand."
        default: return nil
        }
    }
}

struct UserGroupPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ForEach(UserGroup.allCases, id: \.self) { group in
            Toggle(isOn: Binding(
                get: { model.selectedGroups.contains(group) },
                set: { on in
                    if on { model.selectedGroups.insert(group) } else { model.selectedGroups.remove(group) }
                }
            )) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: group.symbol)
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .frame(width: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.title).font(.body.weight(.semibold))
                        Text(group.who).foregroundStyle(.secondary)
                        Text(group.checks)
                        if let note = group.note {
                            Label { Text(note) } icon: { Image(systemName: "info.circle") }
                                .foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
            .toggleStyle(.checkbox)

            if group == .motor && model.selectedGroups.contains(.motor) {
                Stepper("Minimum touch target: \(Int(model.config.minTouchTarget)) pt",
                        value: $model.config.minTouchTarget, in: 24...64)
                    .padding(.leading, 44)
            }
        }

        Label {
            Text("Parts for people who are deaf or hard of hearing, or who have cognitive or learning disabilities (captions, plain language), can't be checked automatically. Please check them by hand.")
        } icon: {
            Image(systemName: "hand.raised")
        }
        .foregroundStyle(.secondary)
    }
}
