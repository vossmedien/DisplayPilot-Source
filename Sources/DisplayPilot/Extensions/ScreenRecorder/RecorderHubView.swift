import RecorderHub
import SwiftUI

struct RecorderHubView: View {
    @ObservedObject var workspace: RecorderWorkspaceStore
    @ObservedObject var hub: RecorderHubStore
    @State var confirmsTermination = false
    @State var confirmsForget = false

    init(workspace: RecorderWorkspaceStore) {
        self.workspace = workspace
        hub = workspace.hubStore
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("recorder.hub.title", "Video-Hub"))
                        .font(.largeTitle.bold())
                    Text(L10n.string(
                        "recorder.hub.subtitle",
                        "Kopple diesen Mac mit einem selbst gehosteten Hub und übertrage ausschließlich fertige .dpvideo-Pakete."
                    ))
                    .foregroundStyle(.secondary)
                }
                connectionCard
                if isPaired { uploadCard }
                privacyCard
            }
            .padding(30)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .task { await hub.restoreConnection() }
        .alert(
            L10n.string("recorder.hub.terminate.title", "Teilupload endgültig löschen?"),
            isPresented: $confirmsTermination
        ) {
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
            Button(L10n.string("recorder.hub.terminate", "Remote löschen"), role: .destructive) {
                Task { await hub.terminateRemoteUpload() }
            }
        } message: {
            Text(L10n.string(
                "recorder.hub.terminate.detail",
                "Der gespeicherte Resume-Checkpoint und der unvollständige Upload werden entfernt. Das lokale .dpvideo bleibt erhalten."
            ))
        }
        .alert(
            L10n.string("recorder.hub.forget.title", "Kopplung dieses Macs entfernen?"),
            isPresented: $confirmsForget
        ) {
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
            Button(L10n.string("recorder.hub.forget", "Kopplung entfernen"), role: .destructive) {
                Task { await hub.forgetPairing() }
            }
        } message: {
            Text(L10n.string(
                "recorder.hub.forget.detail",
                "Das lokale Gerätetoken und die lokale Kopplungskennung werden entfernt. Hub-Videos und die serverseitige Gerätehistorie bleiben unverändert."
            ))
        }
    }

    private var connectionCard: some View {
        RecorderHubCard(title: L10n.string("recorder.hub.connection", "Hub-Verbindung"), icon: "server.rack") {
            HStack(alignment: .firstTextBaseline) {
                TextField("https://videos.example.com", text: $hub.endpointText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(L10n.string("recorder.hub.endpoint", "Hub-URL"))
                    .disabled(hub.uploadState.isActive || hub.hasRetainedCheckpoint)
                Button {
                    Task { await hub.checkConnection() }
                } label: {
                    Label(L10n.string("recorder.hub.check", "Prüfen"), systemImage: "wave.3.right")
                }
                .disabled(hub.endpointText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
            }
            Text(L10n.string(
                "recorder.hub.endpoint.policy",
                "HTTPS ist für entfernte Server zwingend. Unverschlüsseltes HTTP wird nur für localhost, 127.0.0.1 und ::1 akzeptiert; Weiterleitungen werden abgelehnt."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            connectionStatus

            if canPair {
                Divider()
                Text(L10n.string("recorder.hub.pair", "Mac koppeln")).font(.headline)
                Text(L10n.string(
                    "recorder.hub.pair.detail",
                    "Erzeuge im Hub unter Einstellungen einen kurzlebigen Einmalcode. Der resultierende Gerätetoken wird ausschließlich in der macOS-Keychain gespeichert."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                HStack {
                    SecureField(L10n.string("recorder.hub.code", "8-stelliger Pairing-Code"), text: $hub.pairingCode)
                        .textContentType(.oneTimeCode)
                        .frame(width: 220)
                    TextField(L10n.string("recorder.hub.deviceName", "Gerätename"), text: $hub.deviceName)
                        .frame(maxWidth: 280)
                    Button {
                        Task { await hub.pair() }
                    } label: {
                        Label(L10n.string("recorder.hub.pair.action", "Koppeln"), systemImage: "link.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(hub.pairingCode.isEmpty || hub.deviceName.isEmpty || isBusy)
                }
            }

            if isPaired {
                Divider()
                HStack {
                    Button { hub.openHubInBrowser() } label: {
                        Label(L10n.string("recorder.hub.open", "Hub im Browser öffnen"), systemImage: "safari")
                    }
                    Spacer()
                    Button(role: .destructive) { confirmsForget = true } label: {
                        Text(L10n.string("recorder.hub.forget", "Kopplung entfernen"))
                    }
                    .disabled(hub.uploadState.isActive || hub.hasRetainedCheckpoint)
                }
                if hub.uploadState.isActive || hub.hasRetainedCheckpoint {
                    Text(L10n.string(
                        "recorder.hub.forget.uploadBlocked",
                        "Beende oder lösche zuerst den laufenden beziehungsweise pausierten Teilupload. Ohne Gerätetoken kann seine serverseitige Eigentümerschaft nicht übernommen werden."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var connectionStatus: some View {
        switch hub.connectionState {
        case .disconnected:
            StatusMessageView(message: L10n.string("recorder.hub.disconnected", "Noch keine Verbindung geprüft."), style: .info)
        case .checking:
            ProgressView(L10n.string("recorder.hub.checking", "Health und Readiness werden geprüft …"))
        case .ready(let version, let ready):
            StatusMessageView(
                message: ready
                    ? L10n.format("recorder.hub.ready", "Hub %@ ist bereit. Jetzt Pairing-Code eingeben.", version)
                    : L10n.format("recorder.hub.notReady", "Hub %@ antwortet, ist aber noch nicht bereit.", version),
                style: ready ? .info : .warning
            )
        case .pairing:
            ProgressView(L10n.string("recorder.hub.pairing", "Einmalcode wird ausgetauscht …"))
        case .paired(let version, let ready):
            StatusMessageView(
                message: ready
                    ? L10n.format(
                        "recorder.hub.paired",
                        "Gekoppelt mit Hub %@. Das Gerätetoken bleibt bis zum Widerruf oder einer bewussten Neukopplung sicher in der Keychain.",
                        version
                    )
                    : L10n.format(
                        "recorder.hub.pairedNotReady",
                        "Gekoppelt mit Hub %@, der Readiness-Check ist jedoch noch nicht grün. Uploads bleiben bis zur erneuten erfolgreichen Prüfung gesperrt.",
                        version
                    ),
                style: ready ? .info : .warning
            )
        case .pairingRequired(let message):
            StatusMessageView(message: message, style: .warning)
        case .failed(let message):
            StatusMessageView(message: message, style: .error)
        }
    }

    private var uploadCard: some View {
        RecorderHubCard(title: L10n.string("recorder.hub.upload", "Resumierbarer Upload"), icon: "arrow.up.circle") {
            if !workspace.canUploadToHub {
                StatusMessageView(
                    message: L10n.string(
                        "recorder.license.uploadBlocked",
                        "Bestehende Hub-Inhalte bleiben lesbar. Neue Uploads benötigen nach Trial-Ablauf eine aktive Lizenz."
                    ),
                    style: .warning,
                    showsCopyButton: false
                )
            }
            if let warning = hub.uploadRecoveryWarning {
                StatusMessageView(message: warning, style: .warning)
            }
            HStack {
                if let url = hub.selectedPackageURL {
                    Label(url.lastPathComponent, systemImage: "shippingbox")
                        .lineLimit(1)
                    Spacer()
                    Text(fileSize(url)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    Text(L10n.string("recorder.hub.upload.none", "Noch kein .dpvideo ausgewählt"))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                Button {
                    Task { await hub.choosePackage() }
                } label: {
                    Label(L10n.string("recorder.hub.upload.choose", "Paket wählen …"), systemImage: "doc.badge.plus")
                }
                .disabled(hub.uploadState.isActive || hub.hasRetainedCheckpoint)
            }

            if let progress = hub.uploadProgress {
                ProgressView(
                    value: Double(progress.bytesUploaded),
                    total: Double(max(progress.totalBytes, 1))
                ) {
                    Text(L10n.string("recorder.hub.upload.progress", "Upload"))
                } currentValueLabel: {
                    Text("\(ByteCountFormatter.string(fromByteCount: progress.bytesUploaded, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: progress.totalBytes, countStyle: .file))")
                        .font(.caption.monospacedDigit())
                }
            }
            uploadStatus
            HStack {
                switch hub.uploadState {
                case .selected, .paused, .failed:
                    Button {
                        Task { await hub.startOrResumeUpload() }
                    } label: {
                        Label(
                            hub.uploadState == .paused
                                ? L10n.string("recorder.hub.upload.resume", "Fortsetzen")
                                : L10n.string("recorder.hub.upload.start", "Upload starten"),
                            systemImage: "arrow.up.circle.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        hub.selectedPackageURL == nil
                            || !hub.selectedPackageIsUsable
                            || !workspace.canUploadToHub
                            || !isHubReady
                    )
                case .uploading:
                    Button { Task { await hub.pauseUpload() } } label: {
                        Label(L10n.string("recorder.hub.upload.pause", "Pausieren"), systemImage: "pause.fill")
                    }
                    Button { Task { await hub.cancelLocallyAndKeepCheckpoint() } } label: {
                        Text(L10n.string("recorder.hub.upload.closeKeep", "Schließen & Checkpoint behalten"))
                    }
                default:
                    EmptyView()
                }
                Spacer()
                if hub.hasRetainedCheckpoint,
                   hub.uploadState == .paused || isUploadFailure {
                    Button(role: .destructive) { confirmsTermination = true } label: {
                        Text(L10n.string("recorder.hub.terminate", "Teilupload remote löschen"))
                    }
                }
            }
        }
    }

}
