import SwiftUI

private enum MenuBarSettingsPane: String, CaseIterable, Identifiable {
    case items
    case groups
    case behavior

    var id: String { rawValue }

    var title: String {
        switch self {
        case .items:
            L10n.string("menuBar.pane.items", "Symbole")
        case .groups:
            L10n.string("menuBar.pane.groups", "Gruppen")
        case .behavior:
            L10n.string("menuBar.pane.behavior", "Verhalten")
        }
    }
}

struct MenuBarControlSettingsSection: View {
    @ObservedObject var store: MenuBarControlStore
    @ObservedObject var permissionStore: PermissionStore
    @State private var selectedPane = MenuBarSettingsPane.items
    @State private var selectedItemID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            introduction

            if store.configuration.isEnabled, store.hasRuntimeAccess {
                if !hasAccessibilityPermission {
                    permissionNotice
                }
                panePicker
                selectedPaneContent
            }

            if let error = store.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .accessibilityIdentifier("menu-bar-control-settings")
        .onAppear {
            permissionStore.refresh()
            if store.configuration.isEnabled, store.hasRuntimeAccess {
                store.refresh()
            }
        }
    }

    private var panePicker: some View {
        Picker(
            L10n.string("menuBar.navigation", "Menüleisten-Konfiguration"),
            selection: $selectedPane
        ) {
            ForEach(MenuBarSettingsPane.allCases) { pane in
                Text(pane.title).tag(pane)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("menu-bar-settings-pane-picker")
    }

    @ViewBuilder
    private var selectedPaneContent: some View {
        switch selectedPane {
        case .items:
            MenuBarItemSettingsCard(
                store: store,
                hasAccessibilityPermission: hasAccessibilityPermission,
                selectedItemID: $selectedItemID
            )
        case .groups:
            MenuBarGroupSettingsCard(store: store)
        case .behavior:
            managedSection
            shelfSection
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("menuBar.title", "Menüleisten-Organisation"))
                        .font(.headline)
                    Text(L10n.string(
                        "menuBar.detail",
                        "Ordnet Statussymbole in Display-Ablagen und Gruppen. Für jedes Symbol lässt sich festlegen, auf welchen angeschlossenen Monitoren es erreichbar ist."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { store.configuration.isEnabled },
                    set: { store.setEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!store.hasRuntimeAccess)
                .accessibilityLabel(L10n.string(
                    "menuBar.enable",
                    "Menüleisten-Organisation aktivieren"
                ))
                .accessibilityIdentifier("menu-bar-control-enabled")
            }

            if !store.hasRuntimeAccess {
                Label(
                    L10n.string(
                        "menuBar.module.disabled",
                        "Das Menüleisten-Modul ist im Funktionsbaukasten deaktiviert. Die Konfiguration bleibt erhalten."
                    ),
                    systemImage: "shippingbox"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if store.configuration.isEnabled, store.hasRuntimeAccess {
                HStack(spacing: 8) {
                    Label(
                        L10n.plural(
                            "menuBar.detectedCount",
                            count: store.items.count,
                            zero: "Keine Symbole erkannt",
                            one: "Ein Symbol erkannt",
                            other: "%d Symbole erkannt"
                        ),
                        systemImage: "checkmark.circle"
                    )
                    .foregroundStyle(store.items.isEmpty ? Color.secondary : Color.green)

                    Spacer()

                    Button {
                        store.refresh()
                    } label: {
                        Label(L10n.string("common.refresh", "Aktualisieren"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(store.isRefreshing)
                }
                .font(.caption)
            }
        }
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var permissionNotice: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.orange)
            Text(L10n.string(
                "menuBar.permission.detail",
                "Ohne Bedienungshilfen-Zugriff kann DisplayPilot fremde Statussymbole weder erkennen noch anklicken oder verschieben."
            ))
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                permissionStore.request(.accessibility)
            } label: {
                Label(L10n.string("permission.request", "Anfragen"), systemImage: "hand.tap")
            }
            .buttonStyle(.glassProminent)
            .controlSize(.small)
        }
        .padding(12)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var hasAccessibilityPermission: Bool {
        permissionStore.items.first(where: { $0.kind == .accessibility })?.isGranted == true
    }
}
