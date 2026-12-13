import AppKit
import CoreGraphics
import Foundation
import RecorderCapture
import RecorderCore

struct RecorderCursorSample: Sendable {
    var timestamp: CaptureMonotonicTimestamp
    var type: CursorEventType
    var normalizedX: Double
    var normalizedY: Double
    var deltaX: Double?
    var deltaY: Double?
}

enum RecorderCursorCoordinateMapper {
    static func normalizedPoint(_ point: CGPoint, in captureRect: CGRect) -> CGPoint? {
        guard captureRect.width > 0,
              captureRect.height > 0,
              captureRect.contains(point)
        else { return nil }
        return CGPoint(
            x: min(max((point.x - captureRect.minX) / captureRect.width, 0), 1),
            y: min(max((point.y - captureRect.minY) / captureRect.height, 0), 1)
        )
    }
}

@MainActor
final class RecorderCursorEventMonitor {
    typealias Handler = @Sendable (RecorderCursorSample) async -> Void

    private let captureRect: CGRect
    private let handler: Handler
    private var monitor: Any?
    private var lastMoveTimestamp: TimeInterval = 0

    init(captureRect: CGRect, handler: @escaping Handler) {
        self.captureRect = captureRect
        self.handler = handler
    }

    func start() {
        guard monitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .rightMouseDown, .scrollWheel
        ]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.receive(event)
        }
    }

    func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }

    private func receive(_ event: NSEvent) {
        guard let point = RecorderCursorCoordinateMapper.normalizedPoint(
            event.cgEvent?.location ?? NSEvent.mouseLocation,
            in: captureRect
        ) else { return }

        let type: CursorEventType
        switch event.type {
        case .leftMouseDown:
            type = .primaryClick
        case .rightMouseDown:
            type = .secondaryClick
        case .scrollWheel:
            type = .scroll
        default:
            // Keep pointer traffic bounded even if the system posts at a much higher device rate.
            guard event.timestamp - lastMoveTimestamp >= 1.0 / 60.0 else { return }
            lastMoveTimestamp = event.timestamp
            type = .move
        }
        let nanoseconds = max(Int64((event.timestamp * 1_000_000_000).rounded()), 0)
        guard let timestamp = try? CaptureMonotonicTimestamp(nanoseconds: nanoseconds) else { return }
        let sample = RecorderCursorSample(
            timestamp: timestamp,
            type: type,
            normalizedX: point.x,
            normalizedY: point.y,
            deltaX: type == .scroll ? event.scrollingDeltaX : nil,
            deltaY: type == .scroll ? event.scrollingDeltaY : nil
        )
        Task { await handler(sample) }
    }
}

actor RecorderCursorEventWriter {
    private let url: URL
    private let fileManager = FileManager()
    private let handle: FileHandle
    private let encoder = JSONEncoder()
    private var count = 0

    init(workspace: CaptureSegmentWorkspace) throws {
        url = workspace.artifactURL(for: .cursorEvents)
        guard fileManager.createFile(atPath: url.path, contents: nil) else {
            throw RecorderSegmentWriterError.couldNotCreate(CaptureArtifactRole.cursorEvents.rawValue)
        }
        handle = try FileHandle(forWritingTo: url)
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    }

    func append(_ event: CursorEvent) throws {
        var data = try encoder.encode(event)
        data.append(0x0A)
        try handle.write(contentsOf: data)
        count += 1
        if count % 120 == 0 { try handle.synchronize() }
    }

    func finish() throws -> Bool {
        try handle.synchronize()
        try handle.close()
        guard count > 0 else {
            try? fileManager.removeItem(at: url)
            return false
        }
        return true
    }

    func cancel() {
        try? handle.close()
    }
}
