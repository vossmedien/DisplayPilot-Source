import Foundation
import Synchronization

/// The audio of one capture source on its way to one output device. The
/// source's IO thread writes the ring; the device's IO thread reads it through
/// its own resampler and ramps the gain, so sources with independent clocks
/// mix without clicks.
final class AudioMixInput: @unchecked Sendable {
    let ring: AudioRingBuffer
    /// Ring contents and fill estimates use captured frames, not device frames.
    let sourceRate: Double
    /// Source clock divided by device clock; 1 when both run at one rate.
    let rateRatio: Double
    /// Linear gain the render path ramps towards (bit pattern of a Float).
    let targetGainBits: Atomic<UInt32>

    // Owned by the device IO thread only.
    var resampler = AudioDriftResampler()
    /// Last delay generation of the device this input followed; -1 makes the
    /// first cycle land exactly on the device's delay.
    var delayGeneration = -1
    /// Starts silent so a newly routed app fades in instead of popping.
    var currentGain: Float = 0

    init(capacityFrames: Int, sourceRate: Double, rateRatio: Double, gain: Float) {
        ring = AudioRingBuffer(frames: capacityFrames)
        self.sourceRate = sourceRate
        self.rateRatio = rateRatio
        targetGainBits = Atomic(gain.bitPattern)
    }

    var targetGain: Float {
        get { Float(bitPattern: targetGainBits.load(ordering: .relaxed)) }
        set { targetGainBits.store(newValue.bitPattern, ordering: .relaxed) }
    }

    func sourceFrames(forOutputFrames frames: Int) -> Int {
        Int(ceil(Double(frames) * rateRatio))
    }
}

/// A fixed place in a device's mix. Slot objects live as long as their device
/// and are never replaced, so the real-time thread reads them without locks:
/// the control thread publishes an input with a release store of `isActive`,
/// the render thread only touches `input` after an acquire load. A slot is
/// reused only after a grace period longer than any IO cycle.
final class AudioMixSlot: @unchecked Sendable {
    static let reuseGraceSeconds = 0.5

    private let active = Atomic<Bool>(false)
    private(set) var input: AudioMixInput?
    private var releasedAt = Date.distantPast

    var isActive: Bool { active.load(ordering: .acquiring) }

    /// Control thread: true when the slot can take a new input.
    var isReusable: Bool {
        !active.load(ordering: .relaxed) && Date().timeIntervalSince(releasedAt) >= Self.reuseGraceSeconds
    }

    /// Control thread only.
    func attach(_ input: AudioMixInput) {
        self.input = input
        active.store(true, ordering: .releasing)
    }

    /// Control thread only. The input stays referenced until the slot is
    /// reused, so a render cycle that already loaded it keeps it alive.
    func detach() {
        active.store(false, ordering: .releasing)
        releasedAt = Date()
    }
}
