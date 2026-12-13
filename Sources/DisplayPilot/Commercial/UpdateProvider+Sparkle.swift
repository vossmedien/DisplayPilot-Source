import Foundation

#if canImport(Sparkle)
import Sparkle

@MainActor
final class SparkleUpdateProvider: NSObject, UpdateProviding, SPUUpdaterDelegate {
    private let configuration: CommercialConfiguration
    private weak var commercialStateStore: CommercialStateStore?
    private var controller: SPUStandardUpdaterController?
    private var authorizationTask: Task<Void, Never>?
    private var authorization: CommercialUpdateAuthorization?
    private var authorizationGeneration: UInt64?
    let isAvailable = true

    init(
        configuration: CommercialConfiguration,
        commercialStateStore: CommercialStateStore
    ) {
        self.configuration = configuration
        self.commercialStateStore = commercialStateStore
        super.init()
        installControllerIfNeeded()
        commercialStateStore.sessionNetworkSuspensionHandler = { [weak self] in
            self?.suspendForSessionSecurity()
        }
    }

    @discardableResult
    private func installControllerIfNeeded() -> SPUStandardUpdaterController {
        if let controller { return controller }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: self,
            userDriverDelegate: nil
        )
        controller.updater.sendsSystemProfile = false
        // Every real check must first obtain a fresh server-authorized session.
        controller.updater.automaticallyChecksForUpdates = false
        controller.startUpdater()
        self.controller = controller
        return controller
    }

    func checkForUpdates() {
        guard let commercialStateStore,
              commercialStateStore.allowsSessionNetworkRequests,
              commercialStateStore.allowsUpdateChecks,
              !commercialStateStore.isWorking,
              authorizationTask == nil
        else { return }
        let controller = installControllerIfNeeded()
        guard !controller.updater.sessionInProgress else { return }
        authorizationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.authorizeAndCheck()
            self.authorizationTask = nil
        }
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        guard hasCurrentAuthorization else { return nil }
        return authorization?.appcastURL.absoluteString
    }

    func updater(
        _ updater: SPUUpdater,
        shouldProceedWithUpdate updateItem: SUAppcastItem,
        updateCheck: SPUUpdateCheck
    ) throws {
        guard hasCurrentAuthorization,
              authorization?.authorizesAppcastItem(
            version: updateItem.displayVersionString,
            build: updateItem.versionString,
            downloadURL: updateItem.fileURL,
            contentLength: updateItem.contentLength,
            at: Date()
        ) == true else {
            throw CommercialUpdateAuthorizationError.releaseMismatch
        }
    }

    func updater(
        _ updater: SPUUpdater,
        shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem
    ) -> Bool {
        false
    }

    func updater(
        _ updater: SPUUpdater,
        willDownloadUpdate item: SUAppcastItem,
        with request: NSMutableURLRequest
    ) {
        guard hasCurrentAuthorization,
              let authorization,
              authorization.authorizesAppcastItem(
                  version: item.displayVersionString,
                  build: item.versionString,
                  downloadURL: item.fileURL,
                  contentLength: item.contentLength,
                  at: Date()
              ),
              authorization.authorizesDownload(request.url, at: Date())
        else {
            request.setValue(nil, forHTTPHeaderField: "Authorization")
            return
        }
        request.setValue("Bearer \(authorization.bearerToken)", forHTTPHeaderField: "Authorization")
    }

    func updater(
        _ updater: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: (any Error)?
    ) {
        clearAuthorization()
    }

    private func authorizeAndCheck() async {
        guard let commercialStateStore,
              let apiBaseURL = configuration.apiBaseURL,
              let generation = commercialStateStore.captureSessionNetworkGeneration(),
              commercialStateStore.allowsUpdateChecks,
              !commercialStateStore.isWorking
        else { return }
        commercialStateStore.isWorking = true
        commercialStateStore.statusMessage = nil
        commercialStateStore.lastError = nil
        defer { commercialStateStore.finishSessionNetworkOperation() }
        do {
            let response = try await commercialStateStore.requestUpdateSessionV2()
            try commercialStateStore.requireSessionNetworkOperationCurrent(generation)
            let now = try commercialStateStore.trustedClock.now()
            let authorization = try CommercialUpdateAuthorization(
                response: response,
                apiBaseURL: apiBaseURL,
                now: now
            )
            try commercialStateStore.requireSessionNetworkOperationCurrent(generation)
            guard let controller else { throw CancellationError() }
            self.authorization = authorization
            authorizationGeneration = generation
            controller.updater.httpHeaders = [
                "Authorization": "Bearer \(authorization.bearerToken)"
            ]
            try commercialStateStore.requireSessionNetworkOperationCurrent(generation)
            controller.checkForUpdates(nil)
        } catch is CancellationError {
            clearAuthorization()
            return
        } catch {
            clearAuthorization()
            guard commercialStateStore.sessionNetworkOperationIsCurrent(generation) else { return }
            commercialStateStore.lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }

    private var hasCurrentAuthorization: Bool {
        guard let commercialStateStore, let authorizationGeneration else { return false }
        return commercialStateStore.sessionNetworkOperationIsCurrent(authorizationGeneration)
    }

    private func suspendForSessionSecurity() {
        authorizationTask?.cancel()
        clearAuthorization()
        // Sparkle 2.9.5 has no public cancel API. Releasing the standard
        // controller releases SPUUpdater; its deinitializer invalidates the
        // timer and aborts the active driver (appcast or download). A later
        // explicit check creates a fresh updater in the new session generation.
        controller = nil
    }

    private func clearAuthorization() {
        authorization = nil
        authorizationGeneration = nil
        controller?.updater.httpHeaders = nil
    }
}
#endif
