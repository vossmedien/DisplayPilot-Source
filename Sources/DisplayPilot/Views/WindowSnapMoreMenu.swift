import SwiftUI

struct WindowSnapMoreMenu: View {
    let customPresets: [WindowSnapPreset]
    let isDisabled: Bool
    let onApplyAction: (WindowSnapAction) -> Void
    let onApplyPreset: (WindowSnapPreset) -> Void
    let onCapturePreset: () -> Void
    let onApplyTargetState: ((WindowTargetStateAction) -> Void)?
    let onOpenSettings: () -> Void

    init(
        customPresets: [WindowSnapPreset],
        isDisabled: Bool,
        onApplyAction: @escaping (WindowSnapAction) -> Void,
        onApplyPreset: @escaping (WindowSnapPreset) -> Void,
        onCapturePreset: @escaping () -> Void,
        onApplyTargetState: ((WindowTargetStateAction) -> Void)? = nil,
        onOpenSettings: @escaping () -> Void
    ) {
        self.customPresets = customPresets
        self.isDisabled = isDisabled
        self.onApplyAction = onApplyAction
        self.onApplyPreset = onApplyPreset
        self.onCapturePreset = onCapturePreset
        self.onApplyTargetState = onApplyTargetState
        self.onOpenSettings = onOpenSettings
    }

    var body: some View {
        Menu {
            Section(L10n.string("windows.snap.thirds", "Drittel")) {
                actionButton(.leftThird)
                actionButton(.centerThird)
                actionButton(.rightThird)
                actionButton(.leftTwoThirds)
                actionButton(.rightTwoThirds)
            }

            Section(L10n.string("windows.snap.size", "Größe")) {
                actionButton(.almostMaximize)
                actionButton(.maximizeWidth)
                actionButton(.maximizeHeight)
                actionButton(.grow)
                actionButton(.shrink)
            }

            if !customPresets.isEmpty {
                Section(L10n.string("windows.customSnap.title", "Eigene Positionen")) {
                    ForEach(customPresets) { preset in
                        Button(preset.displayName) {
                            onApplyPreset(preset)
                        }
                    }
                }
            }

            if let onApplyTargetState {
                Section(L10n.string("windows.target.state.title", "Fensterstatus")) {
                    ForEach(WindowTargetStateAction.allCases) { action in
                        Button {
                            onApplyTargetState(action)
                        } label: {
                            Label(action.title, systemImage: action.symbolName)
                        }
                        .help(action.help)
                        .accessibilityIdentifier("window-target-state-\(action.id)")
                    }
                }
            }

            Divider()

            Button {
                onCapturePreset()
            } label: {
                Label(
                    L10n.string("windows.customSnap.capture", "Aktuelle Position speichern"),
                    systemImage: "plus"
                )
            }

            Button {
                onOpenSettings()
            } label: {
                Label(
                    L10n.string("windows.settings.open", "Fenster-Einstellungen"),
                    systemImage: "gearshape"
                )
            }
        } label: {
            Label(
                L10n.string("windows.snap.more", "Mehr Positionen"),
                systemImage: "ellipsis.circle"
            )
            .font(.caption.weight(.semibold))
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .disabled(isDisabled)
    }

    private func actionButton(_ action: WindowSnapAction) -> some View {
        Button {
            onApplyAction(action)
        } label: {
            Label(action.title, systemImage: action.symbolName)
        }
    }
}
