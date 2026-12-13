import SwiftUI

struct ClipboardSourceURLButton: View {
    let sourceURL: String?
    var compact = false
    let action: () -> Void

    var body: some View {
        if let url = ClipboardSourceURL.url(sourceURL) {
            Button(action: action) {
                Label(compact ? (url.host ?? url.absoluteString) : url.absoluteString, systemImage: "link")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(.plain)
            .font(.caption2)
            .foregroundStyle(Color.accentColor)
            .help(L10n.format("clipboard.source.webURL", "Website-Quelle: %@", url.absoluteString))
            .accessibilityLabel(L10n.string("clipboard.source.openWebsite", "Quellwebsite öffnen"))
            .accessibilityValue(url.absoluteString)
        }
    }
}
