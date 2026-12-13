import CoreMedia

public enum CaptureClockNormalizerError: Error {
    case missingSynchronizationClock
    case invalidSampleTiming
}

public enum CaptureClockNormalizer {
    public static let hostClock = CMClockGetHostTimeClock()

    public static func normalize(
        _ sampleBuffer: CMSampleBuffer,
        from sourceClock: CMClock,
        to destinationClock: CMClock = hostClock
    ) throws -> CMSampleBuffer {
        try retime(sampleBuffer) { timestamp in
            CMSyncConvertTime(timestamp, from: sourceClock, to: destinationClock)
        }
    }

    /// Moves the complete sample timing group so its presentation timestamp
    /// lands on an authoritative external timestamp. ScreenCaptureKit exposes
    /// the WindowServer display time separately from the buffer PTS on newer
    /// macOS versions; preserving the original offset for every timing entry
    /// keeps decode timing and sample duration intact while binding video to
    /// the same host clock used by audio and camera inputs.
    public static func alignPresentationTime(
        _ sampleBuffer: CMSampleBuffer,
        to presentationTime: CMTime
    ) throws -> CMSampleBuffer {
        guard presentationTime.isValid,
              presentationTime.isNumeric,
              !presentationTime.isIndefinite,
              presentationTime >= .zero
        else { throw CaptureClockNormalizerError.invalidSampleTiming }

        let sourcePresentationTime = sampleBuffer.presentationTimeStamp
        guard sourcePresentationTime.isValid,
              sourcePresentationTime.isNumeric,
              !sourcePresentationTime.isIndefinite,
              sourcePresentationTime >= .zero
        else { throw CaptureClockNormalizerError.invalidSampleTiming }

        let offset = CMTimeSubtract(presentationTime, sourcePresentationTime)
        guard offset.isValid, offset.isNumeric, !offset.isIndefinite else {
            throw CaptureClockNormalizerError.invalidSampleTiming
        }
        return try retime(sampleBuffer) { CMTimeAdd($0, offset) }
    }

    public static func retime(
        _ sampleBuffer: CMSampleBuffer,
        convertingTimestamp convert: (CMTime) -> CMTime
    ) throws -> CMSampleBuffer {
        let timings = try sampleBuffer.sampleTimingInfos().map { timing in
            let presentation = try converted(
                timing.presentationTimeStamp,
                required: true,
                using: convert
            )
            let decode = try converted(
                timing.decodeTimeStamp,
                required: false,
                using: convert
            )
            return CMSampleTimingInfo(
                duration: timing.duration,
                presentationTimeStamp: presentation,
                decodeTimeStamp: decode
            )
        }
        guard !timings.isEmpty else {
            throw CaptureClockNormalizerError.invalidSampleTiming
        }
        return try CMSampleBuffer(copying: sampleBuffer, withNewTiming: timings)
    }

    private static func converted(
        _ timestamp: CMTime,
        required: Bool,
        using convert: (CMTime) -> CMTime
    ) throws -> CMTime {
        guard timestamp.isValid, timestamp.isNumeric, !timestamp.isIndefinite else {
            if required {
                throw CaptureClockNormalizerError.invalidSampleTiming
            }
            return timestamp
        }
        let result = convert(timestamp)
        guard result.isValid, result.isNumeric, !result.isIndefinite, result >= .zero else {
            throw CaptureClockNormalizerError.invalidSampleTiming
        }
        return result
    }
}
