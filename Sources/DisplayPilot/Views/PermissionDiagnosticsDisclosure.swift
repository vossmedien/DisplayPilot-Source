import SwiftUI

struct PermissionDiagnosticsDisclosure: View {
    @ObservedObject var permissionStore: PermissionStore
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.string(
                    "diagnostics.permissions.raw.detail",
                    "Diese Rohwerte helfen bei Support und Fehleranalyse. Sie enthalten keine Bildschirm- oder Eingabeinhalte."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                ForEach(permissionStore.items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.kind.title)
                            .font(.caption.weight(.semibold))
                        Text(item.technicalDetail)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(item.kind.title). \(item.technicalDetail)")
                }
            }
            .padding(.top, 6)
        } label: {
            Label(
                L10n.string("diagnostics.permissions.raw.title", "Rohstatus der macOS-Freigaben"),
                systemImage: "chevron.left.forwardslash.chevron.right"
            )
            .font(.caption.weight(.semibold))
        }
        .accessibilityIdentifier("diagnostics-permission-raw-status")
    }
}
