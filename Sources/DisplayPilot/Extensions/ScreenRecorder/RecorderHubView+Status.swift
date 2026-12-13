import Foundation
import RecorderHub
import SwiftUI

extension RecorderHubView {
    @ViewBuilder
    var uploadStatus: some View {
        switch hub.uploadState {
        case .idle, .selected:
            EmptyView()
        case .uploading:
            StatusMessageView(message: L10n.string("recorder.hub.upload.active", "TUS überträgt begrenzte Chunks mit SHA-256 und serverbestätigtem Offset."), style: .info)
        case .paused:
            StatusMessageView(message: L10n.string("recorder.hub.upload.paused", "Pausiert. Der letzte bestätigte Offset ist lokal gesichert."), style: .warning)
        case .completed(let videoID):
            StatusMessageView(
                message: videoID.map {
                    L10n.format("recorder.hub.upload.completed.id", "Upload atomar veröffentlicht. Video-ID: %@", $0.uuidString.lowercased())
                } ?? L10n.string("recorder.hub.upload.completed", "Upload atomar veröffentlicht."),
                style: .info
            )
        case .failed(let message):
            StatusMessageView(message: message, style: .error)
        }
    }

    var privacyCard: some View {
        RecorderHubCard(title: L10n.string("recorder.hub.boundary", "Klare Daten- und Lizenzgrenze"), icon: "hand.raised") {
            Label(L10n.string("recorder.hub.boundary.media", "Videos und Transkripte liegen ausschließlich im selbst gehosteten Hub."), systemImage: "externaldrive")
            Label(L10n.string("recorder.hub.boundary.ai", "Der Hub führt weder AI-Transkription noch Video-Rendering aus."), systemImage: "brain.head.profile")
            Label(L10n.string("recorder.hub.boundary.license", "Der Commercial Service erhält nur Kauf-, Lizenz-, Geräte-, Hub-Aktivierungs- und Update-Metadaten."), systemImage: "checkmark.shield")
            Label(L10n.string("recorder.hub.boundary.project", "Rohspuren und .displaypilotproject-Bundles werden nicht hochgeladen."), systemImage: "nosign")
        }
    }

    var isPaired: Bool {
        if case .paired = hub.connectionState { return true }
        return false
    }

    var isHubReady: Bool {
        if case .paired(_, let ready) = hub.connectionState { return ready }
        return false
    }

    var canPair: Bool {
        if case .ready(_, let ready) = hub.connectionState { return ready }
        if case .pairingRequired = hub.connectionState { return true }
        return false
    }

    var isBusy: Bool {
        hub.connectionState == .checking || hub.connectionState == .pairing
    }

    var isUploadFailure: Bool {
        if case .failed = hub.uploadState { return true }
        return false
    }

    func fileSize(_ url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}

struct RecorderHubCard<Content: View>: View {
    var title: String
    var icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.headline)
            content
        }
        .padding(16)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(.quaternary) }
    }
}
