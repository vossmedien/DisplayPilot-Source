import Foundation
import RecorderCore

enum RecorderOverlayKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case title
    case callout

    var id: String { rawValue }
}

enum RecorderOverlayMetadataKey {
    static let kind = "displaypilot.overlay.kind"
    static let text = "displaypilot.overlay.text"
    static let positionX = "displaypilot.overlay.position-x"
    static let positionY = "displaypilot.overlay.position-y"
}

struct RecorderOverlayClip: Equatable, Identifiable, Sendable {
    var id: UUID
    var kind: RecorderOverlayKind
    var text: String
    var startMs: Int64
    var durationMs: Int64
    var positionX: Double
    var positionY: Double

    init(
        id: UUID = UUID(),
        kind: RecorderOverlayKind,
        text: String,
        startMs: Int64,
        durationMs: Int64,
        positionX: Double? = nil,
        positionY: Double? = nil
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.startMs = startMs
        self.durationMs = durationMs
        self.positionX = positionX ?? 0.5
        self.positionY = positionY ?? (kind == .title ? 0.18 : 0.76)
    }

    init?(timelineClip: TimelineClip) {
        guard let kindValue = timelineClip.metadata[RecorderOverlayMetadataKey.kind],
              let kind = RecorderOverlayKind(rawValue: kindValue),
              let text = timelineClip.metadata[RecorderOverlayMetadataKey.text],
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        id = timelineClip.id
        self.kind = kind
        self.text = text
        startMs = timelineClip.projectStartMs
        durationMs = timelineClip.durationMs
        positionX = Self.number(timelineClip.metadata[RecorderOverlayMetadataKey.positionX], fallback: 0.5)
        positionY = Self.number(
            timelineClip.metadata[RecorderOverlayMetadataKey.positionY],
            fallback: kind == .title ? 0.18 : 0.76
        )
    }

    var timelineClip: TimelineClip? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= 240,
              startMs >= 0,
              durationMs > 0,
              positionX.isFinite,
              positionY.isFinite,
              (0 ... 1).contains(positionX),
              (0 ... 1).contains(positionY),
              let range = try? MillisecondRange(startMs: 0, endMs: durationMs)
        else { return nil }
        return TimelineClip(
            id: id,
            sourceReferenceID: "inline-overlay:\(id.uuidString.lowercased())",
            sourceRange: range,
            projectStartMs: startMs,
            metadata: [
                RecorderOverlayMetadataKey.kind: kind.rawValue,
                RecorderOverlayMetadataKey.text: trimmed,
                RecorderOverlayMetadataKey.positionX: String(positionX),
                RecorderOverlayMetadataKey.positionY: String(positionY)
            ]
        )
    }

    private static func number(_ raw: String?, fallback: Double) -> Double {
        guard let raw, let number = Double(raw), number.isFinite else { return fallback }
        return min(max(number, 0), 1)
    }
}

extension RecorderProjectDocument {
    var recorderOverlays: [RecorderOverlayClip] {
        manifest.timeline.tracks
            .filter { $0.type == .futureOverlay }
            .flatMap(\.clips)
            .compactMap(RecorderOverlayClip.init(timelineClip:))
            .sorted { ($0.startMs, $0.id.uuidString) < ($1.startMs, $1.id.uuidString) }
    }
}
