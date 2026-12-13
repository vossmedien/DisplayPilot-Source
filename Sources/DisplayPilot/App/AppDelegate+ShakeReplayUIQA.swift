import AppKit
import CoreGraphics
import Foundation

/// Lab replay for the shake detection.
///
/// Invented pointer paths only. Every point is converted through the real
/// production coordinate mapper with the currently connected arrangement and
/// then fed to the real recognizer. No synthetic input is posted, no window is
/// moved and no real title or pointer history is read.
@MainActor
extension AppDelegate {
    func performShakeReplayForUIQA(mode: DisplayPilotUIQAMode) async {
        for _ in 0..<100 where !allowsSessionSensitiveActions {
            try? await Task.sleep(for: .milliseconds(20))
        }

        let geometries = WindowDragSnapScreenGeometry.current()
        var receipt = WindowShakeReplayUIQAReceipt()
        receipt.displayCount = geometries.count
        receipt.mainDisplayHeight = geometries
            .first { $0.quartzFrame.origin == .zero }?
            .quartzFrame.height

        guard !geometries.isEmpty else {
            receipt.message = "No display geometry available"
            finishShakeReplayUIQA(receipt, mode: mode, exitCode: 2)
            return
        }

        let cases = shakeReplayCases(geometry: geometries[0])
        for replayCase in cases {
            let recognized = replay(
                replayCase.samples,
                geometries: geometries
            )
            receipt.cases.append(
                WindowShakeReplayUIQACase(
                    name: replayCase.name,
                    expectsShake: replayCase.expectsShake,
                    recognized: recognized,
                    passed: recognized == replayCase.expectsShake
                )
            )
        }

        // Our own automatic window restore must never count as a shake.
        WindowShakeSuppression.shared.suppress(for: 1.5)
        let suppressedShake = replay(
            shakeReplayCases(geometry: geometries[0]).first { $0.expectsShake }?.samples ?? [],
            geometries: geometries
        )
        WindowShakeSuppression.shared.clear()
        receipt.suppressedShakeRecognized = suppressedShake
        receipt.cases.append(
            WindowShakeReplayUIQACase(
                name: "autoRestoreSuppressed",
                expectsShake: false,
                recognized: suppressedShake,
                passed: !suppressedShake
            )
        )

        receipt.succeeded = receipt.cases.allSatisfy(\.passed)
        receipt.message = receipt.succeeded
            ? "All invented drag and shake paths classified correctly"
            : "At least one invented path was misclassified"
        finishShakeReplayUIQA(
            receipt,
            mode: mode,
            exitCode: receipt.succeeded ? 0 : 1
        )
    }

    private struct ShakeReplayCase {
        let name: String
        let samples: [(CGPoint, TimeInterval)]
        let expectsShake: Bool
    }

    private struct ShakeReplayPath {
        init(start: CGPoint, steps: [CGPoint], stepInterval: TimeInterval) {
            var point = start
            var timestamp: TimeInterval = 0
            var samples: [(CGPoint, TimeInterval)] = [(point, timestamp)]
            for step in steps {
                point.x += step.x
                point.y += step.y
                timestamp += stepInterval
                samples.append((point, timestamp))
            }
            self.samples = samples
        }

        let samples: [(CGPoint, TimeInterval)]
    }

    private func shakeReplayCases(
        geometry: WindowDragSnapScreenGeometry
    ) -> [ShakeReplayCase] {
        let y = geometry.quartzFrame.midY
        let x = geometry.quartzFrame.minX + geometry.quartzFrame.width * 0.8
        return [
            ShakeReplayCase(
                name: "dragToNextMonitorRight",
                samples: ShakeReplayPath(
                    start: CGPoint(x: x, y: y),
                    steps: [.init(x: 90, y: 0), .init(x: -12, y: 0),
                            .init(x: 110, y: 0), .init(x: -9, y: 0),
                            .init(x: 130, y: 0), .init(x: -11, y: 0),
                            .init(x: 150, y: 0)],
                    stepInterval: 0.016
                ).samples,
                expectsShake: false
            ),
            ShakeReplayCase(
                name: "dragToPreviousMonitorLeft",
                samples: ShakeReplayPath(
                    start: CGPoint(x: x, y: y),
                    steps: [.init(x: -100, y: 0), .init(x: 11, y: 0),
                            .init(x: -120, y: 0), .init(x: 10, y: 0),
                            .init(x: -140, y: 0), .init(x: 9, y: 0),
                            .init(x: -160, y: 0)],
                    stepInterval: 0.016
                ).samples,
                expectsShake: false
            ),
            ShakeReplayCase(
                name: "dragToOffsetMonitorUp",
                samples: ShakeReplayPath(
                    start: CGPoint(x: x, y: y),
                    steps: (0..<40).map { index in
                        CGPoint(x: index.isMultiple(of: 2) ? 9 : -9, y: -16)
                    },
                    stepInterval: 0.016
                ).samples,
                expectsShake: false
            ),
            ShakeReplayCase(
                name: "fastThrow",
                samples: ShakeReplayPath(
                    start: CGPoint(x: x, y: y),
                    steps: [.init(x: 700, y: 0), .init(x: 820, y: 0),
                            .init(x: 900, y: 0), .init(x: 760, y: 0)],
                    stepInterval: 0.008
                ).samples,
                expectsShake: false
            ),
            ShakeReplayCase(
                name: "coordinateJump",
                samples: ShakeReplayPath(
                    start: CGPoint(x: x, y: y),
                    steps: [.init(x: 80, y: 0), .init(x: -600, y: 0),
                            .init(x: 600, y: 0), .init(x: 90, y: 0),
                            .init(x: 80, y: 0)],
                    stepInterval: 0.016
                ).samples,
                expectsShake: false
            ),
            ShakeReplayCase(
                name: "deliberateShake",
                samples: ShakeReplayPath(
                    start: CGPoint(x: x, y: y),
                    steps: [.init(x: 82, y: 0), .init(x: -86, y: 0),
                            .init(x: 84, y: 0), .init(x: -80, y: 0),
                            .init(x: 88, y: 0), .init(x: -84, y: 0)],
                    stepInterval: 0.09
                ).samples,
                expectsShake: true
            )
        ]
    }

    private func replay(
        _ samples: [(CGPoint, TimeInterval)],
        geometries: [WindowDragSnapScreenGeometry]
    ) -> Bool {
        guard let first = samples.first else { return false }
        var recognizer = WindowShakeGestureRecognizer()
        recognizer.begin(
            at: WindowDragSnapCoordinateMapper.appKitPoint(
                fromQuartz: first.0,
                geometries: geometries
            ),
            timestamp: first.1
        )
        for sample in samples.dropFirst() {
            let appKitPoint = WindowDragSnapCoordinateMapper.appKitPoint(
                fromQuartz: sample.0,
                geometries: geometries
            )
            if recognizer.record(point: appKitPoint, timestamp: sample.1) {
                return true
            }
        }
        return false
    }

    private func finishShakeReplayUIQA(
        _ receipt: WindowShakeReplayUIQAReceipt,
        mode: DisplayPilotUIQAMode,
        exitCode: Int32
    ) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(receipt).write(
                to: mode.rootDirectory.appendingPathComponent("window-shake-replay-v1.json"),
                options: .atomic
            )
        } catch {
            logger.error("Internal shake replay UI QA receipt failed")
        }
        exit(exitCode)
    }
}

struct WindowShakeReplayUIQACase: Codable {
    let name: String
    let expectsShake: Bool
    let recognized: Bool
    let passed: Bool
}

struct WindowShakeReplayUIQAReceipt: Codable {
    var schemaVersion = 1
    var action = "shake-replay"
    var succeeded = false
    var displayCount = 0
    var mainDisplayHeight: CGFloat?
    var suppressedShakeRecognized = false
    var cases: [WindowShakeReplayUIQACase] = []
    var message = ""
}
