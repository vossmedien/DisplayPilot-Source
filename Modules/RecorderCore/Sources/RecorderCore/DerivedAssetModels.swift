import Foundation

public struct RecorderWaveformEnvelope: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let maximumPeakCount = 120_000

    public var schemaVersion: Int
    public var sourceReferenceID: String
    public var sourceRelativePath: String
    public var sourceDurationMs: Int64
    public var sourceByteCount: Int64
    public var sampleIntervalMs: Int64
    public var peakAmplitudes: [Float]

    public init(
        schemaVersion: Int = currentSchemaVersion,
        sourceReferenceID: String,
        sourceRelativePath: String,
        sourceDurationMs: Int64,
        sourceByteCount: Int64,
        sampleIntervalMs: Int64,
        peakAmplitudes: [Float]
    ) {
        self.schemaVersion = schemaVersion
        self.sourceReferenceID = sourceReferenceID
        self.sourceRelativePath = sourceRelativePath
        self.sourceDurationMs = sourceDurationMs
        self.sourceByteCount = sourceByteCount
        self.sampleIntervalMs = sampleIntervalMs
        self.peakAmplitudes = peakAmplitudes
    }

    public func isValid(for reference: RecorderMediaReference) -> Bool {
        guard schemaVersion == Self.currentSchemaVersion,
              sourceReferenceID == reference.sourceReferenceID,
              sourceRelativePath == reference.relativePath,
              sourceDurationMs == reference.durationMs,
              sourceByteCount == reference.byteCount,
              sampleIntervalMs > 0,
              sourceDurationMs > 0,
              peakAmplitudes.count <= Self.maximumPeakCount,
              peakAmplitudes.count == Self.peakCount(
                  durationMs: sourceDurationMs,
                  sampleIntervalMs: sampleIntervalMs
              )
        else { return false }
        return peakAmplitudes.allSatisfy { $0.isFinite && (0 ... 1).contains($0) }
    }

    public static func peakCount(durationMs: Int64, sampleIntervalMs: Int64) -> Int {
        guard durationMs > 0, sampleIntervalMs > 0 else { return 0 }
        let quotient = durationMs / sampleIntervalMs
        let remainder = durationMs % sampleIntervalMs
        let count = quotient + (remainder == 0 ? 0 : 1)
        return Int(min(count, Int64(Int.max)))
    }
}
