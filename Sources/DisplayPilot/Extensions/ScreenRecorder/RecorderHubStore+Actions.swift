import AppKit
import CryptoKit
import Foundation
import LicenseCore
import RecorderCore
import RecorderHub
import Security
import UniformTypeIdentifiers


@MainActor
final class RecorderHubStore: ObservableObject {
    @Published var endpointText: String
    @Published var pairingCode = ""
    @Published var deviceName: String
    @Published var connectionState: RecorderHubConnectionState = .disconnected
    @Published var uploadState: RecorderHubUploadState = .idle
    @Published var selectedPackageURL: URL?
    @Published var selectedPackageIsUsable = false
    @Published var uploadProgress: TusUploadProgress?
    @Published var hasRetainedCheckpoint = false
    @Published var uploadRecoveryWarning: String?

    static let endpointDefaultsKey = "recorder.hub.endpoint-v1"
    static let deviceIDDefaultsKey = "recorder.hub.device-id-v1"
    static let transferNamespace = UUID(uuidString: "6919cb24-065b-5da0-966d-82ee9580ddbb")!

    let defaults: UserDefaults
    let secretStore: RecorderHubKeychainSecretStore
    let productAccessProvider: @MainActor (ProductCapability) -> Bool
    var uploadTask: Task<Void, Never>?
    var uploadControl: TusUploadControl?
    var activeUploadAttemptID: UUID?
    var activeTransferID: UUID?
    var activeTransferEndpoint: HubEndpoint?
    var restoredCheckpointEndpointID: String?
    var checkpointRestoreInProgressEndpointID: String?

    init(
        defaults: UserDefaults = .standard,
        secretStore: RecorderHubKeychainSecretStore = RecorderHubKeychainSecretStore(),
        productAccessProvider: @escaping @MainActor (ProductCapability) -> Bool = { _ in true }
    ) {
        self.defaults = defaults
        self.secretStore = secretStore
        self.productAccessProvider = productAccessProvider
        endpointText = defaults.string(forKey: Self.endpointDefaultsKey) ?? ""
        deviceName = LocalDeviceIdentity.current.name
    }

    func restoreConnection() async {
        guard !endpointText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        await checkConnection()
    }

    func checkConnection() async {
        connectionState = .checking
        var checkedEndpoint: HubEndpoint?
        do {
            let endpoint = try parsedEndpoint()
            checkedEndpoint = endpoint
            await restoreUploadCheckpointIfNeeded(endpoint: endpoint)
            let client = makeClient(endpoint: endpoint)
            async let live = client.liveStatus()
            async let readiness = client.readiness()
            async let version = client.version()
            _ = try await live
            let ready = try await readiness
            let versionValue = try await version
            defaults.set(endpoint.baseURL.absoluteString, forKey: Self.endpointDefaultsKey)
            endpointText = endpoint.baseURL.absoluteString
            if try await secretStore.loadDeviceCredential(endpointID: endpoint.identifier) != nil {
                // A Keychain entry only proves that this Mac once paired. The
                // authenticated self endpoint is the Hub's current revocation
                // authority and also refreshes the device's last-seen time.
                _ = try await client.currentDevice()
                connectionState = .paired(
                    version: versionValue.version,
                    isReady: ready.ready
                )
            } else {
                connectionState = .ready(version: versionValue.version, isReady: ready.ready)
            }
        } catch {
            if let checkedEndpoint,
               await handleDeviceAuthorizationFailure(error, endpoint: checkedEndpoint) {
                return
            } else {
                connectionState = .failed(Self.safeMessage(error))
            }
        }
    }

    func pair() async {
        guard connectionState != .pairing else { return }
        connectionState = .pairing
        do {
            let endpoint = try parsedEndpoint()
            let code = try HubPairingCode(pairingCode)
            let pairingDeviceID = try await deviceIdentifierForPairing(endpoint: endpoint)
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "development"
            _ = try await makeClient(endpoint: endpoint).pair(
                code: code,
                deviceIdentifier: pairingDeviceID,
                displayName: String(deviceName.prefix(100)),
                appBuild: String(build.prefix(64))
            )
            let client = makeClient(endpoint: endpoint)
            async let readiness = client.readiness()
            async let version = client.version()
            let (readinessValue, versionValue) = try await (readiness, version)
            defaults.set(endpoint.baseURL.absoluteString, forKey: Self.endpointDefaultsKey)
            endpointText = endpoint.baseURL.absoluteString
            pairingCode = ""
            connectionState = .paired(
                version: versionValue.version,
                isReady: readinessValue.ready
            )
        } catch {
            pairingCode = ""
            // Pairing codes are single-use and may expire; keep the pairing
            // controls visible so recovery does not require another health
            // round-trip before a fresh code can be entered.
            connectionState = .pairingRequired(Self.safeMessage(error))
        }
    }

    func forgetPairing() async {
        guard !uploadState.isActive, !hasRetainedCheckpoint else {
            uploadRecoveryWarning = L10n.string(
                "recorder.hub.forget.uploadBlocked",
                "Beende oder lösche zuerst den laufenden beziehungsweise pausierten Teilupload. Ohne Gerätetoken kann seine serverseitige Eigentümerschaft nicht übernommen werden."
            )
            return
        }
        do {
            let endpoint = try parsedEndpoint()
            try await makeClient(endpoint: endpoint).forgetDeviceCredential()
            // The Hub requires continuity proof when a stable device ID is
            // paired again. Once its proof token is intentionally discarded,
            // rotate the local ID so a later pairing is a fresh device.
            defaults.removeObject(forKey: Self.deviceIDDefaultsKey)
            connectionState = .pairingRequired(L10n.string(
                "recorder.hub.pairingRemoved",
                "Die lokale Kopplung wurde entfernt. Erzeuge für eine neue Kopplung einen frischen Einmalcode im Hub."
            ))
            activeUploadAttemptID = nil
            await uploadControl?.cancel()
            uploadTask?.cancel()
            uploadControl = nil
            uploadTask = nil
            activeTransferID = nil
            activeTransferEndpoint = nil
            uploadProgress = nil
            uploadRecoveryWarning = nil
            uploadState = selectedPackageURL == nil ? .idle : .selected
        } catch {
            connectionState = .failed(Self.safeMessage(error))
        }
    }

    func choosePackage() async {
        guard !uploadState.isActive, !hasRetainedCheckpoint else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "dpvideo") ?? .zip]
        let response = await withCheckedContinuation { continuation in
            panel.begin { continuation.resume(returning: $0) }
        }
        guard response == .OK, let url = panel.url else { return }
        selectedPackageURL = url.standardizedFileURL
        selectedPackageIsUsable = true
        activeTransferID = nil
        activeTransferEndpoint = nil
        uploadProgress = nil
        uploadState = .selected
    }

    func startOrResumeUpload() async {
        guard productAccessProvider(.uploadToHub) else {
            uploadState = .failed(L10n.string(
                "recorder.license.uploadBlocked",
                "Nach Trial-Ablauf bleiben vorhandene Hub-Daten lesbar; neue Uploads benötigen eine aktive Lizenz."
            ))
            return
        }
        guard let fileURL = selectedPackageURL,
              selectedPackageIsUsable,
              !uploadState.isActive
        else { return }
        let attemptID = UUID()
        let supersededTask = uploadTask
        activeUploadAttemptID = attemptID
        uploadState = .uploading
        supersededTask?.cancel()
        do {
            let configuredEndpoint = try parsedEndpoint()
            let endpoint: HubEndpoint
            let transferIdentifier: UUID
            if hasRetainedCheckpoint {
                guard let retainedTransferID = activeTransferID,
                      let retainedEndpoint = activeTransferEndpoint,
                      retainedEndpoint == configuredEndpoint
                else {
                    uploadState = .failed(L10n.string(
                        "recorder.hub.upload.endpointChanged",
                        "Der gespeicherte Teilupload gehört zu einem anderen Hub. Stelle dessen Hub-URL wieder her oder lösche den Teilupload bewusst."
                    ))
                    activeUploadAttemptID = nil
                    uploadControl = nil
                    uploadTask = nil
                    return
                }
                endpoint = retainedEndpoint
                transferIdentifier = retainedTransferID
            } else {
                endpoint = configuredEndpoint
                transferIdentifier = try await transferID(endpoint: endpoint, fileURL: fileURL)
            }
            guard activeUploadAttemptID == attemptID else { return }
            activeTransferID = transferIdentifier
            activeTransferEndpoint = endpoint
            let control = TusUploadControl()
            uploadControl = control
            let uploader = try makeUploader(endpoint: endpoint)
            let request = TusUploadRequest(transferID: transferIdentifier, fileURL: fileURL)
            uploadTask = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let result = try await uploader.upload(request, control: control) { progress in
                        await MainActor.run { [weak self] in
                            guard self?.activeUploadAttemptID == attemptID else { return }
                            self?.uploadProgress = progress
                            self?.hasRetainedCheckpoint = true
                        }
                    }
                    guard self.activeUploadAttemptID == attemptID else { return }
                    self.uploadState = .completed(videoID: result.videoID)
                    self.hasRetainedCheckpoint = false
                    self.activeTransferID = nil
                    self.activeTransferEndpoint = nil
                    self.activeUploadAttemptID = nil
                    self.uploadControl = nil
                    self.uploadTask = nil
                } catch TusUploadError.paused {
                    guard self.activeUploadAttemptID == attemptID else { return }
                    self.uploadState = .paused
                    self.activeUploadAttemptID = nil
                    self.uploadControl = nil
                    self.uploadTask = nil
                } catch TusUploadError.cancelled {
                    guard self.activeUploadAttemptID == attemptID else { return }
                    self.uploadState = .paused
                    self.activeUploadAttemptID = nil
                    self.uploadControl = nil
                    self.uploadTask = nil
                } catch {
                    guard self.activeUploadAttemptID == attemptID else { return }
                    self.markSelectedPackageUnusableIfNeeded(error)
                    if await self.handleDeviceAuthorizationFailure(error, endpoint: endpoint) { return }
                    guard self.activeUploadAttemptID == attemptID else { return }
                    self.uploadState = .failed(Self.safeMessage(error))
                    if !self.hasRetainedCheckpoint {
                        self.activeTransferID = nil
                        self.activeTransferEndpoint = nil
                    }
                    self.activeUploadAttemptID = nil
                    self.uploadControl = nil
                    self.uploadTask = nil
                }
            }
        } catch {
            guard activeUploadAttemptID == attemptID else { return }
            markSelectedPackageUnusableIfNeeded(error)
            let failedEndpoint = activeTransferEndpoint ?? (try? parsedEndpoint())
            if let failedEndpoint,
               await handleDeviceAuthorizationFailure(error, endpoint: failedEndpoint) {
                return
            }
            guard activeUploadAttemptID == attemptID else { return }
            uploadState = .failed(Self.safeMessage(error))
            if !hasRetainedCheckpoint {
                activeTransferID = nil
                activeTransferEndpoint = nil
            }
            activeUploadAttemptID = nil
            uploadControl = nil
            uploadTask = nil
        }
    }

    func pauseUpload() async {
        await uploadControl?.pause()
    }

    func cancelLocallyAndKeepCheckpoint() async {
        guard uploadState.isActive || uploadTask != nil else { return }
        let control = uploadControl
        let task = uploadTask
        activeUploadAttemptID = nil
        uploadControl = nil
        uploadTask = nil
        await control?.cancel()
        task?.cancel()
        uploadState = .paused
    }

    func terminateRemoteUpload() async {
        guard hasRetainedCheckpoint,
              let transferID = activeTransferID,
              let endpoint = activeTransferEndpoint
        else { return }
        do {
            try await makeUploader(endpoint: endpoint).terminate(transferID: transferID)
            activeUploadAttemptID = nil
            uploadTask?.cancel()
            uploadControl = nil
            activeTransferID = nil
            activeTransferEndpoint = nil
            hasRetainedCheckpoint = false
            selectedPackageIsUsable = selectedPackageURL != nil
            uploadProgress = nil
            uploadState = selectedPackageURL == nil ? .idle : .selected
        } catch {
            if !(await handleDeviceAuthorizationFailure(error, endpoint: endpoint)) {
                uploadState = .failed(Self.safeMessage(error))
            }
        }
    }

    func openHubInBrowser() {
        guard let endpoint = try? parsedEndpoint() else { return }
        NSWorkspace.shared.open(endpoint.baseURL)
    }

}
