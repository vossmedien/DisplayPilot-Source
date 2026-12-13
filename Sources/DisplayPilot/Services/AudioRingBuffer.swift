import CoreAudio
import Foundation
import Synchronization

/// Lock-free single-producer/single-consumer ring of interleaved stereo
/// samples. The tap thread writes, one device thread reads; neither blocks.
final class AudioRingBuffer: @unchecked Sendable {
    private let storage: UnsafeMutablePointer<Float>
    private let capacity: Int
    private let writeIndex = Atomic<Int>(0)
    private let readIndex = Atomic<Int>(0)
    /// Host time of the most recent write, to interpolate the fill level
    /// between capture blocks.
    private let lastWriteHostTime = Atomic<UInt64>(0)

    /// Capacity in stereo frames.
    init(frames: Int) {
        capacity = frames * 2
        storage = .allocate(capacity: capacity)
        storage.initialize(repeating: 0, count: capacity)
    }

    deinit { storage.deallocate() }

    /// Fill level as if capture wrote continuously: buffered frames plus the
    /// frames captured since the last block, capped at one block.
    func interpolatedFrames(sampleRate: Double, blockFrames: Int) -> Int {
        let last = lastWriteHostTime.load(ordering: .acquiring)
        guard last > 0 else { return availableFrames }
        let nanos = AudioConvertHostTimeToNanos(mach_absolute_time() &- last)
        let elapsed = Int(Double(nanos) / 1_000_000_000 * sampleRate)
        return availableFrames + min(max(elapsed, 0), blockFrames)
    }

    /// Buffered stereo frames not yet read.
    var availableFrames: Int {
        (writeIndex.load(ordering: .acquiring) - readIndex.load(ordering: .acquiring)) / 2
    }

    /// Writes interleaved stereo samples; drops the oldest audio on overflow.
    func write(_ samples: UnsafePointer<Float>, count: Int) {
        let write = writeIndex.load(ordering: .relaxed)
        for offset in 0..<count {
            storage[(write + offset) % capacity] = samples[offset]
        }
        writeIndex.store(write + count, ordering: .releasing)
        lastWriteHostTime.store(mach_absolute_time(), ordering: .releasing)
        let read = readIndex.load(ordering: .acquiring)
        if write + count - read > capacity {
            readIndex.store(write + count - capacity, ordering: .releasing)
        }
    }

    /// Writes silence, e.g. to pre-fill a device's delay.
    func writeSilence(frames: Int) {
        let write = writeIndex.load(ordering: .relaxed)
        for offset in 0..<(frames * 2) { storage[(write + offset) % capacity] = 0 }
        writeIndex.store(write + frames * 2, ordering: .releasing)
    }

    /// Reads one stereo frame, or silence when empty.
    @inline(__always)
    func readFrame() -> (Float, Float) {
        let read = readIndex.load(ordering: .relaxed)
        guard writeIndex.load(ordering: .acquiring) - read >= 2 else { return (0, 0) }
        let frame = (storage[read % capacity], storage[(read + 1) % capacity])
        readIndex.store(read + 2, ordering: .releasing)
        return frame
    }

    /// Reads the stereo frame `offset` frames after the read position without
    /// consuming it. The caller guarantees `offset < availableFrames`.
    @inline(__always)
    func peekFrame(at offset: Int, from read: Int) -> (Float, Float) {
        let index = read + offset * 2
        return (storage[index % capacity], storage[(index + 1) % capacity])
    }

    /// Raw read index for a batch of `peekFrame` calls within one callback.
    var readPosition: Int { readIndex.load(ordering: .relaxed) }

    /// Skips frames to correct clock drift between two devices.
    func skip(frames: Int) {
        let read = readIndex.load(ordering: .relaxed)
        let available = writeIndex.load(ordering: .acquiring) - read
        readIndex.store(read + min(frames * 2, available), ordering: .releasing)
    }
}
