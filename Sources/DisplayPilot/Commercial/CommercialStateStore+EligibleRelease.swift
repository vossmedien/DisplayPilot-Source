import AppKit
import Foundation

extension CommercialStateStore {
    func downloadLastEligibleReleaseV2() async {
        guard requireSessionNetworkRequest() else { return }
        await performV2(successMessage: nil) { generation in
            guard currentReleaseRequiresNewLicense,
                  let apiBaseURL = configuration.apiBaseURL,
                  let sparklePublicKey = eligibleReleaseSparklePublicKey
            else { throw CommercialEligibleReleaseDownloadError.unavailable }
            let response = try await requestUpdateSessionV2()
            try requireSessionNetworkOperationCurrent(generation)
            guard response.releaseSelection == .lastEligible,
                  response.latestReleaseRequiresNewLicense == true,
                  let sparkleSignature = response.sparkleEdSignature
            else { throw CommercialEligibleReleaseDownloadError.unavailable }
            let now = try trustedClock.now()
            let authorization = try CommercialUpdateAuthorization(
                response: response,
                apiBaseURL: apiBaseURL,
                now: now
            )
            try requireSessionNetworkOperationCurrent(generation)
            let downloader = eligibleReleaseDownloader
            let task = Task {
                try await downloader.download(
                    authorization: authorization,
                    sparkleSignature: sparkleSignature,
                    sparklePublicKey: sparklePublicKey,
                    fileManager: .default
                )
            }
            eligibleReleaseDownloadTask = task
            defer { eligibleReleaseDownloadTask = nil }
            let stagedArtifact = try await task.value
            defer { stagedArtifact.discard() }
            try requireSessionNetworkOperationCurrent(generation)
            // The generation check and synchronous move both execute on the
            // main actor. A session-lock event therefore cannot interleave
            // between authorization and the only persistent ZIP write.
            let destination = try stagedArtifact.persist()
            statusMessage = L10n.format(
                "commercial.updates.lastEligibleDownloaded",
                "DisplayPilot %@ wurde sicher in Downloads abgelegt. Beende diese Version vor der Installation.",
                authorization.releaseVersion
            )
            try requireSessionNetworkOperationCurrent(generation)
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        }
    }
}
