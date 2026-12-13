import Foundation

/// Keeps one output device locked to the capture clock without clicks.
///
/// Every device runs on its own crystal, so its buffer slowly fills or drains.
/// Dropping or inserting single samples corrects that but is audible, and
/// Bluetooth devices, which pull large and irregular blocks, made the measured
/// fill level jitter across any tight threshold on almost every cycle. This
/// resampler instead plays back slightly faster or slower (at most
/// ±`maximumRateDeviation`, far below audible pitch change) with linear
/// interpolation, steered by a smoothed PI controller towards the target fill.
/// A large offset and every delay change (`retarget`) are corrected at once
/// and exactly: surplus audio is skipped, a deficit is played as owed silence.
/// Small delay changes used to be left to the rate controller, which needs
/// many seconds for a few milliseconds, so a fresh calibration did not hold.
///
/// State is owned by exactly one device IO thread; it never allocates or locks.
struct AudioDriftResampler {
    static let maximumRateDeviation = 0.002
    /// Offsets beyond this are corrected at once instead of by rate.
    static let jumpThresholdFrames = 960
    // The fill estimate jitters by up to a capture block per cycle. Heavy
    // smoothing and a small proportional term keep the playback rate from
    // wobbling (audible as roughness); the integral absorbs the steady drift.
    private static let smoothing = 0.02
    private static let proportionalGain = 1.0 / 250_000
    private static let integralGain = 1.0 / 40_000_000

    private(set) var ratio = 1.0
    private var phase = 0.0
    private var filteredError = 0.0
    private var integral = 0.0
    /// Output frames of silence still owed by a delay increase.
    private(set) var pendingSilenceFrames = 0

    /// Plays `frames` output frames from `ring`. `fillError` is the measured
    /// buffer fill after this cycle minus the target, in frames (positive =
    /// too much buffered). `rateRatio` is the nominal source/device rate
    /// ratio the drift correction is applied on top of. `write` receives each
    /// output frame.
    mutating func render(
        frames: Int,
        fillError: Int,
        from ring: AudioRingBuffer,
        rateRatio: Double = 1,
        retarget: Bool = false,
        write: (Int, Float, Float) -> Void
    ) {
        // Owed silence plays before the ring does, so it counts as buffered.
        let error = fillError + Int((Double(pendingSilenceFrames) * rateRatio).rounded())
        if retarget || abs(error) > Self.jumpThresholdFrames {
            reset()
            if fillError > 0 {
                ring.skip(frames: fillError)
            } else {
                pendingSilenceFrames = Int((Double(-fillError) / rateRatio).rounded())
            }
        } else {
            filteredError += (Double(error) - filteredError) * Self.smoothing
            integral = min(max(
                integral + filteredError * Self.integralGain,
                -Self.maximumRateDeviation
            ), Self.maximumRateDeviation)
            ratio = 1 + min(max(
                filteredError * Self.proportionalGain + integral,
                -Self.maximumRateDeviation
            ), Self.maximumRateDeviation)
        }

        let silent = min(pendingSilenceFrames, frames)
        for frame in 0..<silent { write(frame, 0, 0) }
        pendingSilenceFrames -= silent
        guard silent < frames else { return }

        let step = ratio * rateRatio
        let available = ring.availableFrames
        let read = ring.readPosition
        var position = phase
        for frame in silent..<frames {
            let index = Int(position)
            guard index + 1 < available else {
                // Underrun: finish the cycle silently rather than repeating audio.
                for rest in frame..<frames { write(rest, 0, 0) }
                break
            }
            let fraction = Float(position - Double(index))
            let (l0, r0) = ring.peekFrame(at: index, from: read)
            let (l1, r1) = ring.peekFrame(at: index + 1, from: read)
            write(frame, l0 + (l1 - l0) * fraction, r0 + (r1 - r0) * fraction)
            position += step
        }
        let consumed = min(Int(position), max(available - 1, 0))
        ring.skip(frames: consumed)
        phase = min(position - Double(consumed), 1)
    }

    private mutating func reset() {
        pendingSilenceFrames = 0
        ratio = 1
        phase = 0
        filteredError = 0
        integral = 0
    }
}
