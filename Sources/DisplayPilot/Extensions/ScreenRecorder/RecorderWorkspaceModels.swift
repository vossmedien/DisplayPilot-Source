import Foundation
import RecorderCapture

enum RecorderWorkspaceSection: String, CaseIterable, Identifiable, Sendable {
    case library
    case record
    case editor
    case transcript
    case export
    case hub

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: L10n.string("recorder.section.library", "Projekte")
        case .record: L10n.string("recorder.section.record", "Aufnehmen")
        case .editor: L10n.string("recorder.section.editor", "Editor")
        case .transcript: L10n.string("recorder.section.transcript", "Transkript & Kapitel")
        case .export: L10n.string("recorder.section.export", "Export")
        case .hub: L10n.string("recorder.section.hub", "Video-Hub")
        }
    }

    var systemImage: String {
        switch self {
        case .library: "square.stack.3d.up"
        case .record: "record.circle"
        case .editor: "timeline.selection"
        case .transcript: "captions.bubble"
        case .export: "square.and.arrow.up"
        case .hub: "server.rack"
        }
    }
}

enum RecorderSourceMode: String, CaseIterable, Identifiable, Sendable {
    case window
    case display
    case region

    var id: String { rawValue }

    var title: String {
        switch self {
        case .window: L10n.string("recorder.source.window", "Fenster")
        case .display: L10n.string("recorder.source.display", "Display")
        case .region: L10n.string("recorder.source.region", "Bereich")
        }
    }

    var systemImage: String {
        switch self {
        case .window: "macwindow"
        case .display: "display"
        case .region: "rectangle.dashed"
        }
    }
}

enum RecorderCaptureQualityChoice: String, CaseIterable, Identifiable, Sendable {
    case compact
    case balanced
    case high
    case custom

    var id: String { rawValue }

    func resolved(using custom: RecorderCustomQualitySettings) -> CaptureQuality {
        switch self {
        case .compact: .compact
        case .balanced: .balanced
        case .high: .high
        case .custom: .custom(custom.captureQuality)
        }
    }
}

struct RecorderCustomQualitySettings: Equatable, Sendable {
    var videoBitRateMbps: Int = 12
    var audioBitRateKbps: Int = 160
    var keyFrameIntervalSeconds: Int = 2

    var captureQuality: CaptureCustomQuality {
        CaptureCustomQuality(
            videoBitRate: videoBitRateMbps * 1_000_000,
            audioBitRate: audioBitRateKbps * 1_000,
            keyFrameIntervalSeconds: keyFrameIntervalSeconds
        )
    }
}

enum RecorderSessionState: Equatable, Sendable {
    case idle
    case selectingSource
    case ready
    case countingDown(Int)
    case recording
    case paused
    case finalizing
    case recoverable(reason: String)
    case failed(message: String)

    var isCapturing: Bool {
        switch self {
        case .countingDown, .recording, .paused, .finalizing: true
        default: false
        }
    }

    var allowsUserCancellation: Bool {
        switch self {
        case .countingDown, .recording, .paused: true
        default: false
        }
    }

    var requiresDiscardConfirmation: Bool {
        self == .recording || self == .paused
    }
}

enum RecorderLifecycleOperation: Equatable, Sendable {
    case pausing
    case resuming
    case stopping
    case cancelling

    var title: String {
        switch self {
        case .pausing:
            L10n.string("recorder.status.pausing", "Aufnahme wird pausiert …")
        case .resuming:
            L10n.string("recorder.status.resuming", "Aufnahme wird fortgesetzt …")
        case .stopping:
            L10n.string("recorder.status.finalizing", "Aufnahme wird gesichert …")
        case .cancelling:
            L10n.string("recorder.status.cancelling", "Aufnahme wird verworfen …")
        }
    }
}

struct RecorderSourceSelectionSummary: Equatable, Sendable {
    var mode: RecorderSourceMode
    var title: String
    var displayID: UInt32?
    var windowID: UInt32?
    var region: CapturePixelRect?

    var isStructurallyValid: Bool {
        switch mode {
        case .window:
            windowID.map { $0 > 0 } == true
        case .display:
            displayID.map { $0 > 0 } == true
        case .region:
            displayID.map { $0 > 0 } == true && region != nil
        }
    }
}

struct RecorderProjectListItem: Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var url: URL
    var modifiedAt: Date
    var durationMs: Int64
    var isRecoverable: Bool
    var recoveryCheckFailed: Bool
}

struct RecorderLiveMetrics: Equatable, Sendable {
    var elapsedMs: Int64 = 0
    var systemAudioLevel: Double = 0
    var microphoneLevel: Double = 0
    var writtenBytes: Int64 = 0
    var availableBytes: Int64 = 0
    var observedScreenFrames: Int64 = 0
    var droppedFrames: Int64 = 0
    var droppedNonScreenSamples: Int64 = 0
    var interruptionCode: String?
    var microphoneDisconnected = false

    var formattedDuration: String {
        let seconds = max(0, elapsedMs / 1_000)
        return String(format: "%02lld:%02lld:%02lld", seconds / 3_600, (seconds / 60) % 60, seconds % 60)
    }

    var droppedFramePercent: Double {
        guard observedScreenFrames > 0 else { return 0 }
        return Double(droppedFrames) / Double(observedScreenFrames) * 100
    }
}
