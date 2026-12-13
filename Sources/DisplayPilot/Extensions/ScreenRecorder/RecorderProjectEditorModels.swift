import Combine
import Foundation
import RecorderCore

enum RecorderProjectEditorStatus: Equatable, Sendable {
    case closed
    case loading
    case ready
    case saving
    case recoveryRequired(message: String)
    case failed(message: String)
}

struct RecorderProjectEditorSelection: Equatable, Sendable {
    var clipIDs: Set<UUID>
    var timeRange: MillisecondRange?

    init(clipIDs: Set<UUID> = [], timeRange: MillisecondRange? = nil) {
        self.clipIDs = clipIDs
        self.timeRange = timeRange
    }
}

struct RecorderProjectRecoveryNotice: Equatable, Sendable {
    let title: String
    let message: String
    let lastCommittedSegment: Int?

    init(state: RecorderRecoveryState) {
        title = "Unterbrochene Aufnahme wiederherstellen"
        lastCommittedSegment = state.lastCommittedSegment >= 0 ? state.lastCommittedSegment : nil
        if let lastCommittedSegment {
            message = "Die Aufnahme wurde nicht vollständig beendet. Bis einschließlich Segment \(lastCommittedSegment) gesicherte Inhalte können weiterbearbeitet werden."
        } else {
            message = "Die Aufnahme wurde nicht vollständig beendet. Bereits gesicherte Inhalte können geprüft und weiterbearbeitet werden."
        }
    }
}

struct RecorderCursorPresentation: Equatable, Sendable {
    var isVisible: Bool
    var scale: Double
    var haloDiameter: Double
    var showsClickHighlight: Bool
    var isSmoothed: Bool
    var style: String

    init(
        isVisible: Bool = true,
        scale: Double = 1,
        haloDiameter: Double = 38,
        showsClickHighlight: Bool = true,
        isSmoothed: Bool = true,
        style: String = "system"
    ) {
        self.isVisible = isVisible
        self.scale = scale
        self.haloDiameter = haloDiameter
        self.showsClickHighlight = showsClickHighlight
        self.isSmoothed = isSmoothed
        self.style = style
    }

    init(metadata: [String: String]) {
        isVisible = metadata["cursor.visible"] != "false"
            && metadata[RecorderCursorMetadataKey.visibility] != "hidden"
        scale = Self.boundedNumber(
            metadata[RecorderCursorMetadataKey.scale],
            defaultValue: 1,
            range: 0.25 ... 4
        )
        haloDiameter = Self.boundedNumber(
            metadata[RecorderCursorMetadataKey.haloDiameter] ?? metadata["cursor.haloSize"],
            defaultValue: 38,
            range: 8 ... 160
        )
        showsClickHighlight = metadata[RecorderCursorMetadataKey.clickHighlight] != "disabled"
        let smoothing = metadata[RecorderCursorMetadataKey.smoothing]
            ?? metadata["cursor.smoothing"]
            ?? "enabled"
        isSmoothed = !["disabled", "false"].contains(smoothing)
        style = metadata[RecorderCursorMetadataKey.style] ?? "system"
    }

    private static func boundedNumber(
        _ rawValue: String?,
        defaultValue: Double,
        range: ClosedRange<Double>
    ) -> Double {
        guard let rawValue,
              let value = Double(rawValue),
              value.isFinite
        else { return defaultValue }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

enum RecorderCursorMetadataKey {
    static let visibility = "displaypilot.cursor.visibility"
    static let scale = "displaypilot.cursor.scale"
    static let haloDiameter = "displaypilot.cursor.halo-diameter"
    static let clickHighlight = "displaypilot.cursor.click-highlight"
    static let smoothing = "displaypilot.cursor.smoothing"
    static let style = "displaypilot.cursor.style"
}

enum RecorderProjectEditorStoreError: Error, Equatable, LocalizedError, Sendable {
    case projectNotLoaded
    case projectAlreadyHasUnsavedChanges
    case unsupportedProjectURL
    case trackMissing(TimelineTrackType)
    case clipMissing(UUID)
    case zoomKeyframeMissing(UUID)
    case zoomSuggestionRequired(UUID)
    case transcriptSegmentMissing(UUID)
    case chapterMissing(UUID)
    case recoveryNotRequired
    case invalidEditorValue
    case productAccessRequired

    var errorDescription: String? {
        switch self {
        case .projectNotLoaded:
            "Es ist kein Aufnahmeprojekt geöffnet."
        case .projectAlreadyHasUnsavedChanges:
            "Das Projekt wurde während des Speicherns erneut geändert."
        case .unsupportedProjectURL:
            "Es kann nur ein DisplayPilot-Aufnahmeprojekt geöffnet werden."
        case .trackMissing:
            "Die benötigte Spur ist im Projekt nicht vorhanden."
        case .clipMissing:
            "Der ausgewählte Clip ist nicht mehr vorhanden."
        case .zoomKeyframeMissing:
            "Der Zoom-Keyframe ist nicht mehr vorhanden."
        case .zoomSuggestionRequired:
            "Der ausgewählte Zoom-Keyframe ist kein KI-Vorschlag."
        case .transcriptSegmentMissing:
            "Das Transkriptsegment ist nicht mehr vorhanden."
        case .chapterMissing:
            "Das Kapitel ist nicht mehr vorhanden."
        case .recoveryNotRequired:
            "Für dieses Projekt ist keine Wiederherstellungsbestätigung erforderlich."
        case .invalidEditorValue:
            "Der eingegebene Wert liegt außerhalb des erlaubten Bereichs."
        case .productAccessRequired:
            L10n.string(
                "recorder.license.editorReadOnly",
                "Dieses Projekt bleibt les- und exportierbar. Änderungen benötigen nach Trial-Ablauf eine aktive Lizenz."
            )
        }
    }
}

protocol RecorderProjectPersisting: Sendable {
    func load(from bundleURL: URL) async throws -> RecorderProjectDocument
    func save(_ document: RecorderProjectDocument, to bundleURL: URL) async throws
}

extension RecorderProjectStore: RecorderProjectPersisting {}
