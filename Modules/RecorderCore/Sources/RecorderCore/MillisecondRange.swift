import Foundation

public struct MillisecondRange: Codable, Equatable, Hashable, Sendable {
    public let startMs: Int64
    public let endMs: Int64

    public init(startMs: Int64, endMs: Int64) throws {
        guard startMs >= 0, endMs > startMs else {
            throw RecorderCoreError.invalidTimeRange(startMs: startMs, endMs: endMs)
        }
        self.startMs = startMs
        self.endMs = endMs
    }

    public var durationMs: Int64 { endMs - startMs }

    public func contains(_ timeMs: Int64) -> Bool {
        startMs <= timeMs && timeMs < endMs
    }

    public func intersection(with other: MillisecondRange) -> MillisecondRange? {
        let start = max(startMs, other.startMs)
        let end = min(endMs, other.endMs)
        return try? MillisecondRange(startMs: start, endMs: end)
    }

    private enum CodingKeys: String, CodingKey {
        case startMs
        case endMs
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            startMs: values.decode(Int64.self, forKey: .startMs),
            endMs: values.decode(Int64.self, forKey: .endMs)
        )
    }
}
