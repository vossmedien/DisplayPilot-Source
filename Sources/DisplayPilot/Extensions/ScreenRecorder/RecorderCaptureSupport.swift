import AVFoundation
import Foundation
import IOKit.pwr_mgt

/// Keeps the display on while frames are being captured, and only then.
final class RecorderDisplaySleepAssertion: @unchecked Sendable {
    private let lock = NSLock()
    private let powerAssertions: any PowerAssertionControlling
    private var assertionID: IOPMAssertionID?

    init(powerAssertions: any PowerAssertionControlling = IOKitPowerAssertionController()) {
        self.powerAssertions = powerAssertions
    }

    deinit { release() }

    func acquire() {
        lock.withLock {
            guard assertionID == nil,
                  case .success(let id) = powerAssertions.createAssertion(
                    type: kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                    reason: "DisplayPilot screen recording" as CFString
                  )
            else { return }
            assertionID = id
        }
    }

    func release() {
        lock.withLock {
            guard let assertionID else { return }
            powerAssertions.releaseAssertion(assertionID)
            self.assertionID = nil
        }
    }
}

/// ScreenCaptureKit keeps delivering after the chosen microphone is unplugged,
/// so the device itself has to be watched.
final class RecorderMicrophoneMonitor: @unchecked Sendable {
    private let center: NotificationCenter
    private var observer: NSObjectProtocol?

    init(
        deviceID: String,
        center: NotificationCenter = .default,
        identifier: @escaping @Sendable (Notification) -> String? = { ($0.object as? AVCaptureDevice)?.uniqueID },
        onDisconnect: @escaping @Sendable () async -> Void
    ) {
        self.center = center
        observer = center.addObserver(
            forName: AVCaptureDevice.wasDisconnectedNotification,
            object: nil,
            queue: nil
        ) { notification in
            guard identifier(notification) == deviceID else { return }
            Task { await onDisconnect() }
        }
    }

    deinit {
        if let observer { center.removeObserver(observer) }
    }
}

enum RecorderVolumeCapacity {
    /// URL caches resource values, which would freeze the free space seen at
    /// the first check for the whole recording.
    static func freshValues(of url: URL, forKeys keys: Set<URLResourceKey>) throws -> URLResourceValues {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return try fresh.resourceValues(forKeys: keys)
    }
}
