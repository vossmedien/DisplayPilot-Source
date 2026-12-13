import DisplayHardwareClient
import DisplayHardwareIPC
import Foundation

enum NativeDisplayBrightnessError: LocalizedError {
    case unsupportedDisplay(String)
    case readFailed(String, Int32)
    case writeFailed(String, Int32)

    var errorDescription: String? {
        switch self {
        case .unsupportedDisplay(let displayName):
            L10n.format(
                "hardware.nativeBrightness.unsupported",
                "%@ bietet keine native macOS-Helligkeitssteuerung.",
                displayName
            )
        case .readFailed(let displayName, let status):
            L10n.format(
                "hardware.nativeBrightness.readFailed",
                "Helligkeit für %@ konnte nicht gelesen werden. Status: %d.",
                displayName,
                status
            )
        case .writeFailed(let displayName, let status):
            L10n.format(
                "hardware.nativeBrightness.writeFailed",
                "Helligkeit für %@ konnte nicht gesetzt werden. Status: %d.",
                displayName,
                status
            )
        }
    }
}

struct NativeDisplayBrightnessService: NativeDisplayBrightnessControlling {
    let scheduler: DisplayHardwareScheduler

    init(scheduler: DisplayHardwareScheduler = DisplayHardwareClientRuntime.sharedScheduler) {
        self.scheduler = scheduler
    }

    func brightness(for display: DimmableDisplay) async throws -> Double {
        let request = DisplayHardwareRequest(
            operation: .getNativeBrightness,
            priority: .userInitiated,
            busIdentifier: display.persistentID ?? "display-\(display.id)",
            displayID: display.id
        )
        let response: DisplayHardwareResponse
        do {
            response = try await scheduler.execute(request)
        } catch {
            throw NativeDisplayBrightnessError.readFailed(
                display.name,
                XPCDDCBridgeClient.status(for: error)
            )
        }
        let status = response.status
        guard status == DisplayHardwareStatus.success else {
            throw status == DisplayHardwareStatus.displayNotFound
                ? NativeDisplayBrightnessError.unsupportedDisplay(display.name)
                : NativeDisplayBrightnessError.readFailed(display.name, status)
        }

        return min(max(Double(response.brightness ?? 1), 0), 1)
    }

    func setBrightness(_ brightness: Double, for display: DimmableDisplay) async throws {
        let clamped = Float(min(max(brightness, 0), 1))
        let request = DisplayHardwareRequest(
            operation: .setNativeBrightness,
            priority: .userInitiated,
            busIdentifier: display.persistentID ?? "display-\(display.id)",
            displayID: display.id,
            brightness: clamped,
            coalescingKey: "native-brightness"
        )
        let status: Int32
        do {
            status = try await scheduler.execute(request).status
        } catch {
            status = XPCDDCBridgeClient.status(for: error)
        }
        guard status == DisplayHardwareStatus.success else {
            throw status == DisplayHardwareStatus.displayNotFound
                ? NativeDisplayBrightnessError.unsupportedDisplay(display.name)
                : NativeDisplayBrightnessError.writeFailed(display.name, status)
        }
    }
}
