import SwiftUI

enum SystemHealthPresentation {
    static func summary(_ snapshot: SystemHealthSnapshot) -> String {
        var parts: [String] = []
        if let battery = snapshot.batteryLevelPercent {
            parts.append(L10n.format("systemHealth.summary.battery", "Akku %.0f %%", battery))
        }
        if let thermal = snapshot.thermalState {
            parts.append(L10n.format("systemHealth.summary.thermal", "Thermal %@", thermal.localizedTitle))
        }
        if let pressure = snapshot.memoryPressure {
            parts.append(L10n.format("systemHealth.summary.memory", "Speicher %@", pressure.localizedTitle))
        }
        if let available = snapshot.networkAvailable {
            let network = available
                ? snapshot.networkInterfaceClass?.localizedTitle ?? L10n.string("systemHealth.network.available", "Verfügbar")
                : L10n.string("systemHealth.network.unavailable", "Nicht verfügbar")
            parts.append(L10n.format("systemHealth.summary.network", "Netzwerk %@", network))
        }
        return parts.isEmpty
            ? L10n.string("systemHealth.summary.waiting", "Systemzustand wird ermittelt …")
            : parts.joined(separator: " · ")
    }
}

struct SystemHealthSummaryView: View {
    @ObservedObject var store: SystemHealthStore
    let surfaceID: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L10n.string("systemHealth.title", "Systemzustand"), systemImage: "gauge.with.dots.needle.50percent")
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("system-health-summary-\(surfaceID)")
            if !store.isFeatureEnabled {
                Text(L10n.string(
                    "systemHealth.disabled",
                    "Deaktiviert. Aktiviere Systemzustände im Funktionsbaukasten oder wähle einen Systemzustands-Trigger."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if let snapshot = store.snapshot {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                    if let battery = snapshot.batteryLevelPercent {
                        metric(
                            L10n.string("systemHealth.battery", "Akku"),
                            value: "\(Int(battery.rounded())) %",
                            icon: "battery.50percent"
                        )
                    }
                    if let source = snapshot.powerSource {
                        metric(
                            L10n.string("systemHealth.power", "Stromquelle"),
                            value: source == .externalPower
                                ? L10n.string("automation.trigger.externalPower", "Netzteil")
                                : L10n.string("automation.trigger.battery", "Batterie"),
                            icon: "powerplug"
                        )
                    }
                    if let thermal = snapshot.thermalState {
                        metric("Thermal", value: thermal.localizedTitle, icon: "thermometer.medium")
                    }
                    if let pressure = snapshot.memoryPressure {
                        metric(
                            L10n.string("systemHealth.memory", "Speicherdruck"),
                            value: pressure.localizedTitle,
                            icon: "memorychip"
                        )
                    }
                    if let bytes = snapshot.freeStorageBytes {
                        metric(
                            L10n.string("systemHealth.storage", "Freier Speicher"),
                            value: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file),
                            icon: "internaldrive"
                        )
                    }
                    if let available = snapshot.networkAvailable {
                        metric(
                            L10n.string("systemHealth.network", "Netzwerk"),
                            value: available
                                ? snapshot.networkInterfaceClass?.localizedTitle ?? "–"
                                : L10n.string("systemHealth.network.unavailable", "Nicht verfügbar"),
                            icon: available ? "network" : "network.slash"
                        )
                    }
                }
            } else {
                ProgressView(L10n.string("systemHealth.summary.waiting", "Systemzustand wird ermittelt …"))
                    .controlSize(.small)
            }
            Text(L10n.string(
                "systemHealth.detail",
                "Nur lokal und nur solange diese Ansicht oder eine aktive Automation die Werte benötigt. Keine Prozesse, Speedtests oder Verlaufsgrafen."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            if store.canInjectQABatteryCrossing {
                Button {
                    store.injectQABatteryCrossing()
                } label: {
                    Label(
                        L10n.string("systemHealth.uiqa.injectBattery", "QA: Akku-Schwelle auslösen"),
                        systemImage: "battery.25percent"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("system-health-uiqa-inject-battery")
            }
        }
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onAppear { store.setSurface(surfaceID, visible: true) }
        .onDisappear { store.setSurface(surfaceID, visible: false) }
    }

    private func metric(_ title: String, value: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2).foregroundStyle(.secondary)
                Text(value).font(.caption.weight(.medium)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .background(.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
    }
}
