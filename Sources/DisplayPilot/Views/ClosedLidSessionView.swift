import DisplayPilotPowerIPC
import ServiceManagement
import SwiftUI

struct ClosedLidSessionView: View {
    @ObservedObject var store: AlwaysAwakeStore
    var isFeatureEnabled = true
    @State private var duration = 1_800
    @State private var allowsBattery = false
    @State private var lowPower = false

    private var isActive: Bool { store.closedLidSnapshot.state == .active }
    private var isBusy: Bool { store.isUpdatingClosedLidSession || store.closedLidSnapshot.state == .restoring }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "laptopcomputer.and.arrow.down")
                    .font(.title2.weight(.regular))
                    .foregroundStyle(isActive ? Color.green : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.string("alwaysAwake.closedDisplay.title", "Zuklappmodus"))
                        .font(.body.weight(.medium))
                    Text(store.closedLidStatusTitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if isBusy { ProgressView().controlSize(.small) }
            }
            Text(L10n.string("alwaysAwake.power.description", "Lass Aufgaben auch ohne externen Monitor weiterlaufen, während dein MacBook geschlossen ist."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            if store.powerHelperAvailability == .enabled {
                if isActive {
                    HStack {
                        if store.closedLidSnapshot.endsAt != nil {
                            Button(L10n.string("alwaysAwake.power.extend", "+30 Minuten")) {
                                Task { await store.extendClosedLidSession(by: 1_800) }
                            }
                            .accessibilityIdentifier("closed-lid-extend")
                        }
                        Spacer()
                        Button(L10n.string("alwaysAwake.closedDisplay.stop", "Zuklappmodus beenden")) {
                            store.stopClosedDisplayMode()
                        }
                        .accessibilityIdentifier("closed-lid-stop")
                    }
                    .disabled(isBusy)
                } else {
                    sessionOptions
                    Button(L10n.string("alwaysAwake.power.start", "Sitzung starten")) {
                        Task {
                            await store.startClosedLidSession(options: .init(
                                durationSeconds: duration == 0 ? nil : TimeInterval(duration),
                                allowsBattery: allowsBattery, enablesLowPowerMode: lowPower
                            ))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isBusy || !isFeatureEnabled)
                    .accessibilityIdentifier("closed-lid-start")
                }
                Text(L10n.string("alwaysAwake.power.lockDetail", "Die Bildschirmsperre bleibt wirksam. Die Sitzung endet bei App-Ende, Benutzerwechsel, hoher Temperatur oder spätestens bei 20 Prozent Akku."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !isActive {
                    Button(L10n.string("alwaysAwake.power.remove", "Energie-Helfer entfernen")) {
                        Task { await store.removePowerHelper() }
                    }
                    .font(.caption).buttonStyle(.link).disabled(isBusy)
                    .accessibilityIdentifier("closed-lid-remove-helper")
                }
            } else {
                helperSetup
            }
        }
        .task { await store.refreshPowerHelperAvailability() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await store.refreshPowerHelperAvailability() }
        }
    }

    private var sessionOptions: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker(L10n.string("alwaysAwake.power.duration", "Dauer"), selection: $duration) {
                Text(L10n.string("alwaysAwake.power.thirtyMinutes", "30 Minuten")).tag(1_800)
                Text(L10n.string("alwaysAwake.power.ninetyMinutes", "90 Minuten")).tag(5_400)
                Text(L10n.string("alwaysAwake.power.untilQuit", "Bis zum Beenden")).tag(0)
            }
            .accessibilityIdentifier("closed-lid-duration")
            Toggle(L10n.string("alwaysAwake.power.allowBattery", "Auch im Akkubetrieb erlauben"), isOn: $allowsBattery)
                .accessibilityIdentifier("closed-lid-allow-battery")
            Toggle(L10n.string("alwaysAwake.power.lowPower", "Während der Sitzung Strom sparen"), isOn: $lowPower)
                .disabled(!store.closedLidSnapshot.lowPowerAvailable)
                .accessibilityIdentifier("closed-lid-low-power")
        }
        .toggleStyle(.checkbox).disabled(isBusy || !isFeatureEnabled)
    }

    @ViewBuilder private var helperSetup: some View {
        switch store.powerHelperAvailability {
        case .notRegistered:
            Text(L10n.string("alwaysAwake.power.setupDetail", "macOS benötigt dafür einmalig einen Energie-Helfer. Du kannst ihn hier wieder entfernen."))
                .font(.caption).foregroundStyle(.secondary)
            Button(L10n.string("alwaysAwake.power.install", "Energie-Helfer einrichten")) {
                Task { await store.installPowerHelper() }
            }
            .disabled(!isFeatureEnabled).accessibilityIdentifier("closed-lid-install-helper")
        case .requiresApproval:
            Text(L10n.string("alwaysAwake.power.approvalDetail", "Erlaube DisplayPilot unter Allgemein → Anmeldeobjekte & Erweiterungen → Im Hintergrund erlauben."))
                .font(.caption).foregroundStyle(.secondary)
            Button(L10n.string("alwaysAwake.power.openApproval", "Freigabe in Systemeinstellungen öffnen")) {
                SMAppService.openSystemSettingsLoginItems()
            }
            .accessibilityIdentifier("closed-lid-open-approval")
        case .notPackaged:
            Text(L10n.string("alwaysAwake.power.missingPackage", "Der Energie-Helfer fehlt in dieser Installation. Installiere den aktuellen vollständigen DisplayPilot-Build."))
                .font(.caption).foregroundStyle(.secondary)
        case .enabled: EmptyView()
        }
    }
}
