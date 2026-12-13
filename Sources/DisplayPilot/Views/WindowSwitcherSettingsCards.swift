import SwiftUI

struct WindowSwitcherPermissionsSettingsCard: View {
    @ObservedObject var permissionStore: PermissionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string("windowSwitcher.permissions", "Berechtigungen"))
                .font(.subheadline.weight(.semibold))

            permissionLine(kind: .inputMonitoring)
            permissionLine(kind: .screenRecording)
            permissionLine(kind: .accessibility)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func permissionLine(kind: PermissionKind) -> some View {
        let item = permissionStore.items.first { $0.kind == kind }
        let state = item?.state ?? .unknown
        let guidance = kind.recoveryGuidance(for: state)
        return HStack(spacing: 8) {
            Image(systemName: item?.isGranted == true ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(item?.isGranted == true ? .green : .orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title)
                Text(guidance.status)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button(L10n.string("permission.request", "Öffnen")) {
                permissionStore.request(kind)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityHint(guidance.actionHint)
            .accessibilityIdentifier("window-switcher-permission-\(kind.rawValue)")
        }
        .font(.caption)
    }
}

struct WindowSwitcherAppearanceSettingsCard: View {
    @Binding var settings: WindowSwitcherSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(
                L10n.string("windowSwitcher.appearance", "Darstellung"),
                selection: $settings.appearanceStyle
            ) {
                ForEach(WindowSwitcherAppearanceStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .help(settings.appearanceStyle.detail)

            Text(settings.appearanceStyle.detail)
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker(
                L10n.string("windowSwitcher.actionBarMode", "Aktionsleiste"),
                selection: $settings.actionBarMode
            ) {
                ForEach(WindowSwitcherActionBarMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .help(settings.actionBarMode.detail)

            Text(settings.actionBarMode.detail)
                .font(.caption2)
                .foregroundStyle(.secondary)

            Picker(
                L10n.string("windowSwitcher.thumbnailSize", "Vorschaugröße"),
                selection: $settings.thumbnailSize
            ) {
                ForEach(WindowSwitcherThumbnailSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            }
            .disabled(settings.appearanceStyle != .thumbnails)
            .help(settings.appearanceStyle == .thumbnails
                ? L10n.string("windowSwitcher.thumbnailSize.help", "Legt fest, wie groß Fenster-Vorschauen im Overlay erscheinen.")
                : L10n.string("windowSwitcher.thumbnailSize.disabled.help", "Nur die Darstellung Vorschauen nutzt Live-Thumbnails."))

            Picker(
                L10n.string("windowSwitcher.ordering", "Sortierung"),
                selection: $settings.ordering
            ) {
                ForEach(WindowSwitcherOrdering.allCases) { ordering in
                    Text(ordering.title).tag(ordering)
                }
            }

            Picker(
                L10n.string("windowSwitcher.screenScope", "Display-Bereich"),
                selection: $settings.screenScope
            ) {
                ForEach(WindowSwitcherScreenScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }

            Picker(
                L10n.string("windowSwitcher.spaceScope", "Space-Bereich"),
                selection: $settings.spaceScope
            ) {
                ForEach(WindowSwitcherSpaceScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct WindowSwitcherFilterSettingsCard: View {
    @Binding var settings: WindowSwitcherSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string("windowSwitcher.filters", "Filter"))
                .font(.subheadline.weight(.semibold))

            Text(L10n.string(
                "windowSwitcher.filter.visibilityAlwaysIncluded",
                "Ausgeblendete Apps bleiben immer in der Liste."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            Toggle(
                L10n.string("windowSwitcher.filter.minimized", "Minimierte Fenster anzeigen"),
                isOn: $settings.filters.includesMinimizedWindows
            )
            Toggle(
                L10n.string("windowSwitcher.filter.fullscreen", "Vollbild-Fenster anzeigen"),
                isOn: $settings.filters.includesFullscreenWindows
            )
            Toggle(
                L10n.string("windowSwitcher.filter.windowless", "Apps ohne Fenster anzeigen"),
                isOn: $settings.filters.includesWindowlessApps
            )
            Toggle(
                L10n.string("windowSwitcher.filter.focused", "Aktuelles Fenster anzeigen"),
                isOn: $settings.filters.includesFocusedWindow
            )
            Toggle(
                L10n.string("windowSwitcher.search.enabled", "Tippen sucht nach App und Fenstertitel"),
                isOn: $settings.search.isEnabled
            )
            Toggle(
                L10n.string("windowSwitcher.search.apps", "App-Namen durchsuchen"),
                isOn: $settings.search.searchesAppNames
            )
            .disabled(!settings.search.isEnabled)
            Toggle(
                L10n.string("windowSwitcher.search.titles", "Fenstertitel durchsuchen"),
                isOn: $settings.search.searchesWindowTitles
            )
            .disabled(!settings.search.isEnabled)
        }
        .toggleStyle(.switch)
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct WindowSwitcherActionSettingsCard: View {
    @Binding var settings: WindowSwitcherSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.string("windowSwitcher.actions", "Aktionsleiste"))
                    .font(.subheadline.weight(.semibold))
                Text(
                    L10n.string(
                        "windowSwitcher.actions.detail",
                        "Legt fest, welche Schnellaktionen ausschließlich im ⌥-Tab-Fensterwechsler sichtbar sind; das Snap-HUD von Schütteln oder Control-Option-Klick ist separat."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(WindowSwitcherAction.configurableActions) { action in
                    Toggle(action.title, isOn: actionEnabledBinding(action))
                        .help(action.help)
                }
            }
        }
        .toggleStyle(.switch)
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func actionEnabledBinding(_ action: WindowSwitcherAction) -> Binding<Bool> {
        Binding(
            get: {
                settings.isActionEnabled(action)
            },
            set: { isEnabled in
                if isEnabled {
                    if !settings.enabledActions.contains(action) {
                        settings.enabledActions.append(action)
                    }
                } else {
                    settings.enabledActions.removeAll { $0 == action }
                }
            }
        )
    }
}
