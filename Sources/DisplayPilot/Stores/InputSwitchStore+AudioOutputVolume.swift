import Foundation

/// The LG TV's HDMI audio follows the TV's own volume, which macOS cannot set
/// but webOS can. Playing together uses this to raise a quiet TV instead of
/// turning every other device down.
extension InputSwitchStore: ExternalOutputVolumeControlling {
    func canControlVolume(ofAudioOutputUID uid: String) -> Bool {
        let signature = DisplayIdentity.lgHardwareSignature
        let prefix = DisplayAudioOutputIdentity.uidPrefix(vendorID: signature.vendorID, productID: signature.productID)
        return !isSessionSecuritySuspended
            && isLocalNetworkControlEnabled
            && !lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && uid.uppercased().hasPrefix(prefix)
    }

    func volume(ofAudioOutputUID uid: String) async -> Double? {
        guard canControlVolume(ofAudioOutputUID: uid),
              let result = try? await webOSService.currentVolume(
                host: lgHost, usesSecureWebSocket: lgUsesSecureWebSocket, clientKey: lgClientKey
              )
        else { return nil }
        apply(result)
        return lgVolume
    }

    func setVolume(_ volume: Double, ofAudioOutputUID uid: String) async -> Bool {
        guard canControlVolume(ofAudioOutputUID: uid) else { return false }
        let clamped = min(max(volume, 0), 1)
        // A slider write still in flight must not land after this one.
        lgVolumeWriteTask?.cancel()
        lgVolumeWriteSerial &+= 1
        await rateLimiter.wait(for: "webos-volume")
        guard let result = try? await webOSService.setVolume(
            host: lgHost, usesSecureWebSocket: lgUsesSecureWebSocket, clientKey: lgClientKey, normalizedVolume: clamped
        ) else { return false }
        if let clientKey = result.clientKey, !clientKey.isEmpty { lgClientKey = clientKey }
        lgVolume = clamped
        lgVolumeLastReadAt = Date()
        return true
    }
}
