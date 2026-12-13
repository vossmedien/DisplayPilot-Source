import Foundation
import SwiftUI

extension DisplayPopoverView {
    var presetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: presetColumns, spacing: 8) {
                ForEach(visiblePresets) { preset in
                    PresetTile(
                        preset: preset,
                        title: title(for: preset),
                        subtitle: subtitle(for: preset),
                        isActive: isActive(preset),
                        isDisabled: store.isWorking
                    ) {
                        applyDisplayPreset(preset)
                    }
                }
            }

            Button {
                onOpenDisplayArrangement()
            } label: {
                Label(L10n.string("layout.openArrangement", "macOS Display-Einstellungen"), systemImage: "rectangle.3.group")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .help(L10n.string(
                "layout.openArrangement.help",
                "Öffnet die macOS Display-Einstellungen."
            ))
        }
    }

    var presetColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]
    }

    func isActive(_ preset: DisplayPreset) -> Bool {
        switch preset.kind {
        case .workspace(let scope):
            return store.snapshot.state.workspaceScope == scope
        case .displaySet(let selection):
            return store.snapshot.activeExternalDisplayKeys == selection.activeDisplayKeys
        }
    }

    var visiblePresets: [DisplayPreset] {
        DisplayPreset.visible(for: dimmingStore.displays)
    }

    func title(for preset: DisplayPreset) -> String {
        guard case .workspace(let scope) = preset.kind else {
            return preset.title
        }

        return switch scope {
        case .builtInOnly:
            "Nur \(displayNameStore.displayName(for: .builtIn))"
        case .builtInAndLG:
            "\(displayNameStore.displayName(for: .builtIn)) + \(displayNameStore.displayName(for: .lg))"
        case .builtInAndUltrawide:
            "\(displayNameStore.displayName(for: .builtIn)) + \(displayNameStore.displayName(for: .ultrawide))"
        case .all:
            L10n.string("layout.allDisplays", "Alle Displays")
        }
    }

    func subtitle(for preset: DisplayPreset) -> String {
        guard case .workspace(let scope) = preset.kind else {
            return preset.subtitle
        }

        return switch scope {
        case .builtInOnly:
            L10n.string("layout.subtitle.externalOff", "Externe aus")
        case .builtInAndLG:
            L10n.string("layout.subtitle.ultrawideMirrors", "34 aus")
        case .builtInAndUltrawide:
            L10n.string("layout.subtitle.lgMirrors", "LG aus")
        case .all:
            L10n.string("layout.subtitle.extended", "Erweitert")
        }
    }
}
