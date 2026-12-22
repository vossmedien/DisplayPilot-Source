import SwiftUI

extension SettingsView {
    var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: L10n.string("appearance.title", "Darstellung"),
                systemImage: "circle.lefthalf.filled"
            )

            Text(L10n.string(
                "appearance.detail",
                "Legt das Erscheinungsbild für DisplayPilot, Popups und Overlays fest."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            Picker(
                L10n.string("appearance.title", "Darstellung"),
                selection: Binding(
                    get: { settingsStore.settings.appearance },
                    set: { settingsStore.setAppearance($0) }
                )
            ) {
                ForEach(AppAppearance.allCases) { appearance in
                    Label(appearance.localizedTitle, systemImage: appearance.systemImage)
                        .tag(appearance)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var updatesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(
                title: L10n.string("updates.title", "Updates"),
                systemImage: "arrow.trianglehead.2.clockwise.rotate.90"
            )
            HStack {
                Text(L10n.format(
                    "updates.installedVersion",
                    "DisplayPilot %@ (Build %@)",
                    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev",
                    Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.string("updates.check", "Nach Updates suchen")) {
                    updateService.checkForUpdates()
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("check-for-updates")
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var launchAtLoginSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(
                L10n.string("settings.launchAtLogin", "Beim Login starten"),
                isOn: Binding(
                    get: { launchAtLoginStore.isEnabled },
                    set: { launchAtLoginStore.setEnabled($0) }
                )
            )
            .toggleStyle(.switch)

            if let error = launchAtLoginStore.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var alwaysAwakeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: L10n.string("alwaysAwake.title", "Always Awake"), systemImage: "cup.and.saucer")

            Toggle(
                L10n.string("alwaysAwake.session.toggle", "Wachhalten aktiv"),
                isOn: Binding(
                    get: { alwaysAwakeStore.isEnabled },
                    set: { alwaysAwakeStore.setEnabled($0) }
                )
            )
            .toggleStyle(.switch)
            .disabled(!isAlwaysAwakeModuleEnabled)
            .accessibilityIdentifier("always-awake-session-toggle")

            if isAlwaysAwakeModuleEnabled {
                Text(L10n.string(
                    "alwaysAwake.session.help",
                    "Dieser Schalter startet oder beendet nur die aktuelle Wachhalten-Sitzung. Das Modul bleibt im Funktionsbaukasten aktiviert."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Label(
                    L10n.string(
                        "alwaysAwake.module.disabled.help",
                        "Das Wachhalten-Modul ist im Funktionsbaukasten deaktiviert."
                    ),
                    systemImage: "puzzlepiece.extension"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
            }

            Text(L10n.string(
                "alwaysAwake.detail",
                "Verhindert Display-Ruhezustand, Bildschirmschoner-Idle und automatischen System-Ruhezustand, solange DisplayPilot läuft."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            LabeledContent(L10n.string("alwaysAwake.duration.default", "Standarddauer")) {
                Picker(
                    L10n.string("alwaysAwake.duration.default", "Standarddauer"),
                    selection: Binding(
                        get: { alwaysAwakeStore.configuration.defaultDuration },
                        set: { alwaysAwakeStore.setDefaultDuration($0) }
                    )
                ) {
                    ForEach(AlwaysAwakeDuration.allCases, id: \.self) { duration in
                        Text(duration.localizedTitle).tag(duration)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }

            if alwaysAwakeStore.isEnabled {
                Label(alwaysAwakeStore.activeStatusTitle, systemImage: "timer")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            }

            Divider()

            ClosedLidSessionView(store: alwaysAwakeStore, isFeatureEnabled: isAlwaysAwakeModuleEnabled)

            Divider()

            Toggle(
                L10n.string("alwaysAwake.preventDisplaySleep", "Display-Ruhezustand verhindern"),
                isOn: Binding(
                    get: { alwaysAwakeStore.configuration.preventsDisplaySleep },
                    set: { alwaysAwakeStore.setPreventsDisplaySleep($0) }
                )
            )
            .toggleStyle(.checkbox)

            Toggle(
                L10n.string("alwaysAwake.preventSystemSleep", "System-Ruhezustand verhindern"),
                isOn: Binding(
                    get: { alwaysAwakeStore.configuration.preventsSystemSleep },
                    set: { alwaysAwakeStore.setPreventsSystemSleep($0) }
                )
            )
            .toggleStyle(.checkbox)

            Toggle(
                L10n.string("alwaysAwake.preventScreenSaver", "Bildschirmschoner-Idle verhindern"),
                isOn: Binding(
                    get: { alwaysAwakeStore.configuration.preventsScreenSaver },
                    set: { alwaysAwakeStore.setPreventsScreenSaver($0) }
                )
            )
            .toggleStyle(.checkbox)
            .help(L10n.string(
                "alwaysAwake.preventScreenSaver.help",
                "Solange Wach halten aktiv ist, sendet DisplayPilot regelmäßig lokale Benutzeraktivität."
            ))

            if let error = alwaysAwakeStore.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var isAlwaysAwakeModuleEnabled: Bool {
        DisplayPilotFeatureCatalog.isEnabled(.alwaysAwake, settings: settingsStore.settings)
    }
}
