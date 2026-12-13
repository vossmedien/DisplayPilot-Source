import Foundation

public enum CursorZoomSuggestionPolicyError: Error, Equatable, Sendable {
    case minimumSpacingOutOfBounds
    case leadInOutOfBounds
    case scaleOutOfBounds
}

/// Bounded, deterministic rules for turning deliberate cursor clicks into
/// reviewable zoom suggestions. The engine never accepts a suggestion itself.
public struct CursorZoomSuggestionPolicy: Equatable, Sendable {
    public static let trainingDefault = CursorZoomSuggestionPolicy(
        uncheckedMinimumSpacingMs: 2_500,
        leadInMs: 300,
        scale: 1.8
    )

    public let minimumSpacingMs: Int64
    public let leadInMs: Int64
    public let scale: Double

    public init(
        minimumSpacingMs: Int64,
        leadInMs: Int64,
        scale: Double
    ) throws {
        guard (500 ... 60_000).contains(minimumSpacingMs) else {
            throw CursorZoomSuggestionPolicyError.minimumSpacingOutOfBounds
        }
        guard (0 ... 5_000).contains(leadInMs) else {
            throw CursorZoomSuggestionPolicyError.leadInOutOfBounds
        }
        guard scale.isFinite, (1.1 ... 4).contains(scale) else {
            throw CursorZoomSuggestionPolicyError.scaleOutOfBounds
        }
        self.minimumSpacingMs = minimumSpacingMs
        self.leadInMs = leadInMs
        self.scale = scale
    }

    private init(
        uncheckedMinimumSpacingMs minimumSpacingMs: Int64,
        leadInMs: Int64,
        scale: Double
    ) {
        self.minimumSpacingMs = minimumSpacingMs
        self.leadInMs = leadInMs
        self.scale = scale
    }
}

public enum CursorZoomSuggestionEngine {
    public static func suggestions(
        cursorEvents: [CursorEvent],
        durationMs: Int64,
        projectID: UUID,
        policy: CursorZoomSuggestionPolicy = .trainingDefault
    ) -> [ZoomKeyframe] {
        guard durationMs > 0 else { return [] }
        let candidates = cursorEvents
            .filter { event in
                (event.type == .primaryClick || event.type == .secondaryClick)
                    && (0 ... durationMs).contains(event.timeMs)
                    && event.normalizedX.isFinite
                    && event.normalizedY.isFinite
                    && (0 ... 1).contains(event.normalizedX)
                    && (0 ... 1).contains(event.normalizedY)
            }
            .sorted {
                ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString)
            }

        var lastAcceptedEventTime: Int64?
        return candidates.compactMap { event in
            if let lastAcceptedEventTime,
               event.timeMs - lastAcceptedEventTime < policy.minimumSpacingMs {
                return nil
            }
            lastAcceptedEventTime = event.timeMs
            let suggestionTime = max(0, event.timeMs - policy.leadInMs)
            return ZoomKeyframe(
                id: StableUUID.derived(
                    from: projectID,
                    discriminator: "cursor-zoom:\(event.id.uuidString.lowercased()):\(policy.minimumSpacingMs):\(policy.leadInMs):\(policy.scale)"
                ),
                timeMs: suggestionTime,
                scale: policy.scale,
                focusX: event.normalizedX,
                focusY: event.normalizedY,
                isSuggested: true,
                isAccepted: false
            )
        }
    }
}
