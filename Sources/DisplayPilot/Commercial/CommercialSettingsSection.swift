import SwiftUI
import LicenseCore
struct CommercialSettingsSection: View {
    @ObservedObject var store: CommercialStateStore
    let updateProvider: any UpdateProviding
    @State var email = ""
    @State var licenseKey = ""
    @State var deviceLabel = LocalDeviceIdentity.current.name
    @State var deviceRenameDrafts: [UUID: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard
            if store.isCommerceVisible {
                if store.isManagedFullAccessActive {
                    managedAccessCard
                } else {
                    activationCard
                    deviceCard
                }
            }
            updateCard
        }
        .accessibilityIdentifier("commercial-settings-section")
        .task {
            if store.usesV2Runtime { await store.refreshReleaseCatalogV2() }
        }
    }

    private var statusCard: some View {
        settingsCard {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: statusSymbol)
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(statusTitle).font(.headline)
                        Spacer()
                        Text(store.allowsProductActions
                             ? L10n.string("commercial.state.available", "Verfügbar")
                             : L10n.string("commercial.state.actionNeeded", "Handlung nötig"))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(statusColor.opacity(0.14), in: Capsule())
                    }
                    Text(statusDetail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let message = store.statusMessage {
                        Label(message, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    if let error = store.lastError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("commercial-error")
                    }
                }
            }
        }
    }

    private var activationCard: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: L10n.string("commercial.activation.title", "Trial und Lizenz"), systemImage: "key")
                Text(L10n.string(
                    "commercial.product.promiseV2",
                    "29,90 EUR einmalig · 14 Tage vollständig testen · 3 eigene Macs · 1 selbst gehosteter Video Hub · 24 Monate Updates. Keine Abos, Credits oder Zusatzpakete."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let summary = store.v2ReceiptSummary {
                    receiptSummary(summary)
                }
                TextField(L10n.string("commercial.email", "E-Mail"), text: $email)
                    .textContentType(.emailAddress)
                    .accessibilityIdentifier("commercial-email")
                TextField(L10n.string("commercial.deviceName", "Gerätename"), text: $deviceLabel)
                    .accessibilityIdentifier("commercial-device-label")
                SecureField(L10n.string("commercial.licenseKey", "Lizenzschlüssel"), text: $licenseKey)
                    .accessibilityIdentifier("commercial-license-key")
                HStack(spacing: 8) {
                    Button(L10n.string("commercial.startTrial", "14-Tage-Trial starten")) {
                        Task { await store.startTrial(email: email, deviceLabel: deviceLabel) }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(
                        !store.allowsSessionNetworkRequests ||
                        store.isWorking ||
                        email.isEmpty ||
                        store.state != .trialNotStarted
                    )
                    .accessibilityIdentifier("commercial-start-trial")

                    Button(L10n.string("commercial.activate", "Lizenz aktivieren")) {
                        Task { await store.activate(licenseKey: licenseKey, deviceLabel: deviceLabel) }
                    }
                    .buttonStyle(.glass)
                    .disabled(!store.allowsSessionNetworkRequests || store.isWorking || licenseKey.isEmpty)
                    .accessibilityIdentifier("commercial-activate")

                    Button(L10n.string("commercial.buy", "Kaufen")) { store.openPurchasePage() }
                        .buttonStyle(.glass)
                        .disabled(!store.allowsSessionNetworkRequests)
                }
                HStack {
                    Button(L10n.string("commercial.restore", "Lizenz-Mail anfordern")) {
                        Task { await store.restore(email: email) }
                    }
                    .buttonStyle(.link)
                    .disabled(!store.allowsSessionNetworkRequests || store.isWorking || email.isEmpty)
                    Spacer()
                    Button(L10n.string("commercial.refresh", "Status aktualisieren")) {
                        Task { await store.refreshEntitlement() }
                    }
                    .buttonStyle(.link)
                    .disabled(
                        !store.allowsSessionNetworkRequests ||
                        store.isWorking ||
                        !store.allowsManualEntitlementRefresh
                    )
                    .accessibilityIdentifier("commercial-refresh-entitlement")
                }
            }
        }
    }

    private var deviceCard: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: L10n.string("commercial.devices.title", "Aktivierte Macs"), systemImage: "laptopcomputer.and.iphone")
                if store.devices.isEmpty {
                    Text(L10n.string(
                        "commercial.devices.empty",
                        "Aktive Geräte erscheinen nach der Lizenzaktivierung oder Aktualisierung."
                    ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.devices) { device in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                if store.usesV2Runtime {
                                    TextField(
                                        L10n.string("commercial.devices.renamePlaceholder", "Gerätename"),
                                        text: renameBinding(for: device)
                                    )
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 220)
                                    .accessibilityIdentifier("commercial-device-name-\(device.id.uuidString)")
                                } else {
                                    Text(device.label).font(.subheadline.weight(.semibold))
                                }
                                Text(String(device.installationID.prefix(16)) + "…")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.usesV2Runtime {
                                Button(L10n.string("commercial.rename", "Umbenennen")) {
                                    let label = normalizedRename(for: device)
                                    Task { await store.renameDevice(device, label: label) }
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                                .disabled(
                                    !store.allowsSessionNetworkRequests ||
                                    store.isWorking ||
                                    !renameIsValid(for: device)
                                )
                                .accessibilityIdentifier("commercial-rename-device-\(device.id.uuidString)")
                            }
                            Button(L10n.string("commercial.deactivate", "Deaktivieren"), role: .destructive) {
                                Task { await store.deactivateDevice(device) }
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .disabled(
                                !store.allowsSessionNetworkRequests ||
                                store.isWorking ||
                                device.installationID == store.installationID
                            )
                        }
                        if device.id != store.devices.last?.id { Divider() }
                    }
                }
            }
        }
    }

}
