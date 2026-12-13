import Foundation
import SwiftUI

extension DisplayPopoverView {
    var productAccessNotice: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.trianglebadge.exclamationmark")
                .foregroundStyle(.orange)
            Text(L10n.string(
                "commercial.productActions.popoverDisabled",
                "Steuerungen benötigen einen aktiven Trial oder eine Lizenz. Bestehende Recorder-Projekte bleiben erreichbar."
            ))
            .font(.caption)
            Spacer(minLength: 8)
            Button(L10n.string("commercial.productActions.openLicense", "Lizenz öffnen")) {
                onOpenLicenseSettings()
            }
            .buttonStyle(.glassProminent)
        }
        .padding(10)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "display.2")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 2) {
                Text("DisplayPilot")
                    .font(.headline)
                Text(store.snapshot.state.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if store.isWorking {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    store.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .help(L10n.string("common.refresh", "Aktualisieren"))
            }
        }
    }

    var quickActionBar: some View {
        LazyVGrid(columns: quickActionColumns, spacing: 7) {
            if showsDisplayQuickActions {
                QuickActionIconButton(
                    title: L10n.string("popover.quick.oneDisplay", "Ein Display"),
                    systemImage: "macbook",
                    isActive: isActive(.builtInOnlyVisible),
                    isDisabled: store.isWorking
                ) {
                    applyBuiltInDisplayOnly()
                }
                .help(L10n.string("popover.quick.oneDisplay.help", "Nutzt das MacBook als einzige Arbeitsfläche und holt Fenster dorthin."))

                QuickActionIconButton(
                    title: L10n.string("popover.quick.allDisplays", "Alle Displays"),
                    systemImage: "display.2",
                    isActive: isActive(.extendedWorkspace),
                    isDisabled: store.isWorking
                ) {
                    applyDisplayPreset(.extendedWorkspace)
                }
                .help(L10n.string("layout.allDisplays", "Alle Displays"))

                QuickActionIconButton(
                    title: L10n.string("layout.openArrangement", "macOS Display-Einstellungen"),
                    systemImage: "rectangle.3.group",
                    isActive: false,
                    isDisabled: false
                ) {
                    onOpenDisplayArrangement()
                }
                .help(L10n.string("layout.openArrangement.help", "Öffnet die macOS Display-Einstellungen."))
            }

            if showsAlwaysAwakeQuickAction {
                AlwaysAwakeQuickMenu(store: alwaysAwakeStore, showsClosedLidOptions: $showsClosedLidOptions)
            }
        }
    }

    /// Closed-lid options shown inline: a nested popover inside the status popover
    /// counted as an outside click and closed everything at once.
    var closedLidOptionsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ClosedLidSessionView(store: alwaysAwakeStore)
            if let error = alwaysAwakeStore.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button {
                showsClosedLidOptions = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(6)
            .help(L10n.string("common.close", "Schließen"))
            .accessibilityLabel(L10n.string("common.close", "Schließen"))
            .accessibilityIdentifier("closed-lid-options-close")
        }
    }

    private var quickActionColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: 7),
            count: max(1, (showsDisplayQuickActions ? 3 : 0) + (showsAlwaysAwakeQuickAction ? 1 : 0))
        )
    }

}
