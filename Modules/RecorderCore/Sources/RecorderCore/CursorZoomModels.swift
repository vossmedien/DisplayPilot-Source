import Foundation

public struct CursorEventType: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public static let move = Self(rawValue: "move")
    public static let primaryClick = Self(rawValue: "primary-click")
    public static let secondaryClick = Self(rawValue: "secondary-click")
    public static let scroll = Self(rawValue: "scroll")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct CursorEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var timeMs: Int64
    public var type: CursorEventType
    public var normalizedX: Double
    public var normalizedY: Double
    public var deltaX: Double?
    public var deltaY: Double?
    public var sourceReferenceID: String?
    public var sourceTimeMs: Int64?

    public init(
        id: UUID = UUID(),
        timeMs: Int64,
        type: CursorEventType,
        normalizedX: Double,
        normalizedY: Double,
        deltaX: Double? = nil,
        deltaY: Double? = nil,
        sourceReferenceID: String? = nil,
        sourceTimeMs: Int64? = nil
    ) {
        self.id = id
        self.timeMs = timeMs
        self.type = type
        self.normalizedX = normalizedX
        self.normalizedY = normalizedY
        self.deltaX = deltaX
        self.deltaY = deltaY
        self.sourceReferenceID = sourceReferenceID
        self.sourceTimeMs = sourceTimeMs
    }
}

public struct ZoomKeyframe: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var timeMs: Int64
    public var scale: Double
    public var focusX: Double
    public var focusY: Double
    public var isSuggested: Bool
    public var isAccepted: Bool

    public init(
        id: UUID = UUID(),
        timeMs: Int64,
        scale: Double,
        focusX: Double,
        focusY: Double,
        isSuggested: Bool,
        isAccepted: Bool
    ) {
        self.id = id
        self.timeMs = timeMs
        self.scale = scale
        self.focusX = focusX
        self.focusY = focusY
        self.isSuggested = isSuggested
        self.isAccepted = isAccepted
    }
}
