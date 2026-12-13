import RecorderCapture
import SwiftUI

extension RecorderSetupView {
    func frameRateTitle(_ value: CaptureFrameRate) -> String {
        L10n.format("recorder.framerate.value", "%lld fps", value.rawValue)
    }

    func resolutionTitle(_ resolution: CaptureOutputResolution) -> String {
        switch resolution {
        case .source: L10n.string("recorder.resolution.source", "Quelle")
        case .ultraHD4K: "4K"
        case .qhd1440: "1440p"
        case .fullHD1080: "1080p"
        case .hd720: "720p"
        }
    }

    func devicePicker(
        title: String,
        selection: Binding<String?>,
        devices: [RecorderDeviceChoice]
    ) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Picker("", selection: selection) {
                ForEach(devices) { device in
                    Text(device.name).tag(Optional(device.id))
                }
            }
            .labelsHidden()
            .frame(width: 280)
        }
        .padding(.leading, 22)
    }

    func mediaPermissionRow(
        kind: PermissionKind,
        state: PermissionGrantState,
        isRequesting: Bool,
        request: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: kind.systemImage)
                .foregroundStyle(permissionColor(state))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(permissionTitle(state, isRequesting: isRequesting))
                    .font(.caption.weight(.semibold))
                Text(permissionDetail(state))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if state == .needsApproval {
                Button(L10n.string("recorder.permission.request", "Anfragen"), action: request)
                    .disabled(isRequesting)
            } else if state == .missing {
                Button(L10n.string("recorder.permission.openSettings", "Systemeinstellungen")) {
                    SystemPermissionSettingsOpener().openSettings(for: kind)
                }
            }
        }
        .padding(.leading, 22)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recorder-permission-\(kind.rawValue)")
    }

    func unavailableDeviceRow(icon: String, message: String) -> some View {
        Label(message, systemImage: icon)
            .font(.caption)
            .foregroundStyle(.orange)
            .padding(.leading, 22)
            .accessibilityIdentifier("recorder-media-device-unavailable")
    }

    func permissionTitle(_ state: PermissionGrantState, isRequesting: Bool) -> String {
        if isRequesting {
            return L10n.string("recorder.permission.requesting", "macOS-Bestätigung läuft …")
        }
        return state.title
    }

    func permissionDetail(_ state: PermissionGrantState) -> String {
        switch state {
        case .granted:
            L10n.string("recorder.permission.ready", "Die Spur ist für die nächste Aufnahme bereit.")
        case .needsApproval:
            L10n.string("recorder.permission.pending", "Die Freigabe wird nur für diese bewusst aktivierte Spur angefragt.")
        case .missing:
            L10n.string(
                "recorder.permission.missing",
                "Der Zugriff fehlt. Aufnahmen ohne diese optionale Spur bleiben möglich."
            )
        case .systemManaged:
            L10n.string(
                "recorder.permission.systemManaged",
                "Eine macOS- oder Geräteverwaltungsvorgabe verhindert die Freigabe; reine Bildschirmaufnahmen bleiben möglich."
            )
        case .unknown:
            L10n.string("recorder.permission.unknown", "Der aktuelle macOS-Status konnte nicht sicher bestimmt werden.")
        }
    }

    func permissionColor(_ state: PermissionGrantState) -> Color {
        switch state {
        case .granted: .green
        case .needsApproval: .yellow
        case .missing: .orange
        case .systemManaged: .blue
        case .unknown: .secondary
        }
    }
}
