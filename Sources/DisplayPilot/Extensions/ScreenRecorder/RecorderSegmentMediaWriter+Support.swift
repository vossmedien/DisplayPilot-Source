@preconcurrency import AVFoundation
import AudioToolbox
import CoreMedia
import Foundation
import RecorderCapture

extension RecorderSegmentMediaWriter {
    static func makeSink(
        role: CaptureArtifactRole,
        mediaType: AVMediaType,
        outputSettings: [String: Any],
        workspace: CaptureSegmentWorkspace
    ) throws -> Sink {
        let fileType: AVFileType = mediaType == .audio ? .m4a : .mov
        let url = workspace.artifactURL(for: role)
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: url, fileType: fileType)
        } catch {
            throw RecorderSegmentWriterError.couldNotCreate(role.rawValue)
        }
        writer.shouldOptimizeForNetworkUse = false
        let input = AVAssetWriterInput(mediaType: mediaType, outputSettings: outputSettings)
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else {
            throw RecorderSegmentWriterError.couldNotCreate(role.rawValue)
        }
        writer.add(input)
        return Sink(role: role, writer: writer, input: input)
    }
}

extension RecorderSegmentMediaWriter {
    /// Starts the encoders ahead of the first sample so that a handover between
    /// segments does not have to wait for them.
    func prepare() throws {
        for sink in sinks.values where sink.writer.status == .unknown {
            guard sink.writer.startWriting() else {
                throw RecorderSegmentWriterError.couldNotStart(sink.role.rawValue)
            }
        }
    }

    func startAll(at timestamp: CMTime) throws {
        try prepare()
        for sink in sinks.values {
            sink.writer.startSession(atSourceTime: timestamp)
        }
    }

    /// ScreenCaptureKit sends no frames while the picture is unchanged, so the
    /// last frame has to be repeated up to the requested end.
    func extend(to endTime: CMTime) throws {
        guard let sessionStartTime, endTime > sessionStartTime else { return }
        let frameDuration = CMTime(value: 1, timescale: 30)
        if let screen = sinks[.screen], let lastScreenSample {
            let tailTime = endTime - frameDuration
            if tailTime > lastScreenSample.presentationTimestamp,
               screen.input.isReadyForMoreMediaData {
                let tail = try CaptureClockNormalizer.alignPresentationTime(
                    lastScreenSample.sampleBuffer,
                    to: tailTime
                )
                guard screen.input.append(tail) else {
                    throw RecorderSegmentWriterError.appendFailed(screen.role.rawValue)
                }
            }
        }
        for sink in sinks.values where sink.writer.status == .writing {
            sink.writer.endSession(atSourceTime: endTime)
        }
    }
}

enum RecorderAudioMeter {
    static func normalizedLevel(_ sampleBuffer: CMSampleBuffer) -> Double {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              streamDescription.pointee.mFormatID == kAudioFormatLinearPCM
        else { return 0 }

        let format = streamDescription.pointee
        guard format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0 else { return 0 }

        var requiredSize = 0
        let sizeStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &requiredSize,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: nil
        )
        guard sizeStatus == noErr,
              requiredSize >= MemoryLayout<AudioBufferList>.size,
              requiredSize <= 64 * 1_024
        else { return 0 }

        let storage = UnsafeMutableRawPointer.allocate(
            byteCount: requiredSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { storage.deallocate() }
        let list = storage.bindMemory(to: AudioBufferList.self, capacity: 1)
        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: list,
            bufferListSize: requiredSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return 0 }

        var sum = 0.0
        var sampleCount = 0
        for buffer in UnsafeMutableAudioBufferListPointer(list) where sampleCount < 8_192 {
            guard let data = buffer.mData else { continue }
            let remaining = 8_192 - sampleCount
            let bytes = Int(buffer.mDataByteSize)
            if format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
               format.mBitsPerChannel == 32 {
                let values = data.assumingMemoryBound(to: Float.self)
                let count = min(bytes / MemoryLayout<Float>.size, remaining)
                for index in 0..<count {
                    let value = Double(values[index])
                    guard value.isFinite else { continue }
                    sum += value * value
                    sampleCount += 1
                }
            } else if format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                      format.mBitsPerChannel == 64 {
                let values = data.assumingMemoryBound(to: Double.self)
                let count = min(bytes / MemoryLayout<Double>.size, remaining)
                for index in 0..<count {
                    let value = values[index]
                    guard value.isFinite else { continue }
                    sum += value * value
                    sampleCount += 1
                }
            } else if format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0,
                      format.mBitsPerChannel == 16 {
                let values = data.assumingMemoryBound(to: Int16.self)
                let count = min(bytes / MemoryLayout<Int16>.size, remaining)
                for index in 0..<count {
                    let value = Double(values[index]) / 32_768
                    sum += value * value
                    sampleCount += 1
                }
            } else if format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0,
                      format.mBitsPerChannel == 32 {
                let values = data.assumingMemoryBound(to: Int32.self)
                let count = min(bytes / MemoryLayout<Int32>.size, remaining)
                for index in 0..<count {
                    let value = Double(values[index]) / 2_147_483_648
                    sum += value * value
                    sampleCount += 1
                }
            } else {
                return 0
            }
        }
        guard sampleCount > 0 else { return 0 }
        let rms = sqrt(sum / Double(sampleCount))
        return min(max((20 * log10(max(rms, 0.000_001)) + 60) / 60, 0), 1)
    }
}
