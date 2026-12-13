import SwiftUI

struct ExtensionPermissionNotice: View {
    @Environment(\.featureCenterTextSize) private var featureCenterTextSize
    let descriptor: DisplayPilotExtensionDescriptor
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    let onPermissionsChanged: () -> Void

    @State private var showsPermissionWizard = false

    private var displayedPermissions: Set<PermissionKind> {
        descriptor.id == .screenRecorder
            ? descriptor.requiredPermissions.union([.screenRecording])
            : descriptor.requiredPermissions
    }

    private var missingPermissions: [PermissionKind] {
        displayedPermissions.filter { permission in
            permissionStore.items.first(where: { $0.kind == permission })?.state != .granted
        }
    }

    var body: some View {
        let permissionLayout = featureCenterTextSize.usesStackedControls
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout())
        Group {
            if missingPermissions.isEmpty {
                Label(
                    descriptor.id == .screenRecorder
                        ? L10n.string(
                            "extension.screenRecorder.permission.ready",
                            "Bildschirmaufnahme für neue Aufnahmen ist aktiv. Bibliothek und Export bleiben davon unabhängig."
                        )
                        : L10n.string("extension.permission.ready", "Benötigte Berechtigungen sind aktiv."),
                    systemImage: "checkmark.shield"
                )
                .foregroundStyle(.green)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                permissionLayout {
                    Label(
                        descriptor.id == .screenRecorder
                            ? L10n.format(
                                "extension.screenRecorder.permission.missing",
                                "Für neue Aufnahmen einzurichten: %@. Bibliothek und Export bleiben verfügbar.",
                                missingPermissions.map(\.title).joined(separator: ", ")
                            )
                            : L10n.format(
                                "extension.permission.missing",
                                "Noch einzurichten: %@.",
                                missingPermissions.map(\.title).joined(separator: ", ")
                            ),
                        systemImage: "exclamationmark.triangle"
                    )
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    if !featureCenterTextSize.usesStackedControls { Spacer() }
                    Button(L10n.string("permission.wizard.configure", "Einrichten")) {
                        showsPermissionWizard = true
                    }
                    .controlSize(featureCenterTextSize.usesStackedControls ? .regular : .small)
                }
            }
        }
        .featureCenterFont(.caption)
        .sheet(isPresented: $showsPermissionWizard) {
            PermissionWizardView(
                permissionStore: permissionStore,
                inputSwitchStore: inputSwitchStore,
                plan: PermissionWizardPlan(
                    permissions: PermissionKind.allCases.filter(displayedPermissions.contains),
                    featureTitle: descriptor.title
                ),
                onStatusChanged: onPermissionsChanged
            )
        }
    }
}
