import SwiftUI

struct WindowPermissionInlineWarning: View {
    let onRequest: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.string("windows.permission.title", "Bedienungshilfen erforderlich"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)

                Text(L10n.string(
                    "windows.permission.detail",
                    "Fenster holen, zurückschicken, speichern und snappen benötigen Bedienungshilfen-Zugriff für die aktuelle DisplayPilot-App unter /Applications."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button {
                onRequest()
            } label: {
                Label(L10n.string("windows.permission.open", "Erlauben"), systemImage: "lock.open")
                    .labelStyle(.iconOnly)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
            .help(L10n.string("windows.permission.open", "Erlauben"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.orange.opacity(0.28), lineWidth: 1)
        }
    }
}
