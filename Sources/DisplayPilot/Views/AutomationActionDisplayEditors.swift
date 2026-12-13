import SwiftUI

struct AutomationDisplayActiveActionEditor: View {
    let displayID: String
    let isActive: Bool
    let displayTargets: [AutomationDisplayTarget]
    let onChange: (String, Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            AutomationDisplayPicker(selection: displayID, displayTargets: displayTargets) {
                onChange($0, isActive)
            }
            Toggle(
                L10n.string("automation.action.displayActive.toggle", "Aktiv"),
                isOn: Binding(get: { isActive }, set: { onChange(displayID, $0) })
            )
            .toggleStyle(.switch)
        }
    }
}

struct AutomationBrightnessActionEditor: View {
    let displayID: String
    let value: Double
    let displayTargets: [AutomationDisplayTarget]
    let onChange: (String, Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            AutomationDisplayPicker(selection: displayID, displayTargets: displayTargets) {
                onChange($0, value)
            }
            Slider(
                value: Binding(get: { value }, set: { onChange(displayID, $0) }),
                in: 0...1,
                step: 0.05
            )
            .frame(width: 110)
            Text("\(Int((value * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
    }
}

struct AutomationScalingActionEditor: View {
    let displayID: String
    let optionID: String
    let displayTargets: [AutomationDisplayTarget]
    let scaleOptions: [String: [DisplayScaleOption]]
    let onChange: (String, String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            AutomationDisplayPicker(selection: displayID, displayTargets: displayTargets) { newDisplayID in
                onChange(newDisplayID, scaleOptions[newDisplayID]?.first?.id ?? "")
            }
            Picker(
                L10n.string("automation.action.setScaling", "Skalierung setzen"),
                selection: Binding(get: { optionID }, set: { onChange(displayID, $0) })
            ) {
                ForEach(scaleOptions[displayID] ?? []) { option in
                    Text("\(option.title) · \(option.detail)").tag(option.id)
                }
                if hasSavedOptionFallback {
                    Text(L10n.format("automation.scaling.savedOption", "Gespeicherte Skalierung: %@", optionID)).tag(optionID)
                }
                if (scaleOptions[displayID] ?? []).isEmpty {
                    Text(L10n.string("scaling.noModes", "Keine skalierbaren Modi für die aktuell sichtbaren Displays gefunden.")).tag("")
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }

    private var hasSavedOptionFallback: Bool {
        !(scaleOptions[displayID] ?? []).contains(where: { $0.id == optionID }) && !optionID.isEmpty
    }
}

struct AutomationMoveWindowDisplayActionEditor: View {
    let displayID: String
    let displayTargets: [AutomationDisplayTarget]
    let onChange: (String) -> Void

    var body: some View {
        AutomationDisplayPicker(selection: displayID, displayTargets: displayTargets, onSelect: onChange)
    }
}

struct AutomationDisplayPicker: View {
    let selection: String
    let displayTargets: [AutomationDisplayTarget]
    let onSelect: (String) -> Void

    var body: some View {
        Picker(
            L10n.string("settings.displayNames", "Monitor-Namen"),
            selection: Binding(get: { selection }, set: { onSelect($0) })
        ) {
            ForEach(targetsIncludingSelection) { target in
                Text(target.name).tag(target.id)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private var targetsIncludingSelection: [AutomationDisplayTarget] {
        guard !selection.isEmpty,
              !displayTargets.contains(where: { $0.id == selection })
        else {
            return displayTargets
        }

        return displayTargets + [
            AutomationDisplayTarget(
                id: selection,
                name: L10n.format("automation.display.savedTarget", "Gespeichertes Display: %@", selection)
            )
        ]
    }
}
