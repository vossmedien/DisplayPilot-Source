import Foundation
import SwiftUI

struct RecorderWorkspaceHUD: View {
    @ObservedObject var store: RecorderWorkspaceStore

    var body: some View {
        HStack(spacing: 11) {
            Circle()
                .fill(store.sessionState == .paused ? .orange : .red)
                .frame(width: 10, height: 10)
            if store.lifecycleOperation != nil {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(hudTitle)
            }
            Text(hudTitle)
                .font(.headline.monospacedDigit())
            if case .recording = store.sessionState {
                if store.capturesSystemAudio {
                    Label {
                        RecorderLevelMeter(
                            level: store.metrics.systemAudioLevel,
                            accessibilityLabel: L10n.string("recorder.level.systemAudio", "Systemaudiopegel")
                        )
                            .frame(width: 48)
                    } icon: {
                        Image(systemName: "speaker.wave.2")
                    }
                    .font(.caption2)
                }
                if store.capturesMicrophone {
                    Label {
                        RecorderLevelMeter(
                            level: store.metrics.microphoneLevel,
                            accessibilityLabel: L10n.string("recorder.level.microphone", "Mikrofonpegel")
                        )
                            .frame(width: 48)
                    } icon: {
                        Image(systemName: "mic")
                    }
                    .font(.caption2)
                }
                if store.capturesCamera {
                    Image(systemName: "camera.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel(L10n.string("recorder.hud.cameraActive", "Kamera aktiv"))
                }
                Text(storageTitle)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                if store.metrics.observedScreenFrames > 0 {
                    Text(frameTitle)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(store.metrics.droppedFramePercent > 0.1 ? .red : .secondary)
                        .accessibilityLabel(L10n.string("recorder.hud.frameMetrics", "Bildschirmframe-Metrik"))
                }
            }
            Button {
                Task { await store.pauseOrResume() }
            } label: {
                Image(systemName: store.sessionState == .paused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.borderless)
            .disabled(!canPause)
            .accessibilityLabel(pauseOrResumeTitle)
            .accessibilityIdentifier("recorder-hud-pause-resume")
            .help(pauseOrResumeTitle)
            Button {
                Task { try? await store.stopRecording() }
            } label: {
                Image(systemName: "stop.fill").foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .disabled(!canStop)
            .accessibilityLabel(L10n.string("recorder.hud.stop", "Aufnahme stoppen"))
            .accessibilityIdentifier("recorder-hud-stop")
            .help(L10n.string("recorder.hud.stop", "Aufnahme stoppen"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.thickMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
    }

    private var hudTitle: String {
        if let operation = store.lifecycleOperation { return operation.title }
        switch store.sessionState {
        case .countingDown(let value): return "\(value)"
        case .paused: return L10n.string("recorder.status.paused", "Pausiert")
        case .finalizing: return L10n.string("recorder.status.finalizing", "Wird gesichert …")
        default: return store.metrics.formattedDuration
        }
    }

    private var canPause: Bool {
        store.canPauseOrResumeRecording
    }

    private var canStop: Bool { store.canStopRecording }

    private var pauseOrResumeTitle: String {
        store.sessionState == .paused
            ? L10n.string("recorder.hud.resume", "Aufnahme fortsetzen")
            : L10n.string("recorder.hud.pause", "Aufnahme pausieren")
    }

    private var storageTitle: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        let written = formatter.string(fromByteCount: store.metrics.writtenBytes)
        let available = formatter.string(fromByteCount: store.metrics.availableBytes)
        return L10n.format("recorder.hud.storage", "%@ · %@ frei", written, available)
    }

    private var frameTitle: String {
        L10n.format(
            "recorder.hud.frames",
            "%lld Frames · %.3f %% verworfen",
            store.metrics.observedScreenFrames,
            store.metrics.droppedFramePercent
        )
    }
}

struct RecorderLevelMeter: View {
    var level: Double
    var accessibilityLabel: String

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.18))
                Capsule()
                    .fill(level > 0.82 ? .red : .green)
                    .frame(width: proxy.size.width * min(max(level, 0), 1))
            }
        }
        .frame(height: 5)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(Int(level * 100)) %")
    }
}

struct RecorderCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(.quaternary, lineWidth: 1)
            }
    }
}

struct RecorderPickerField<Content: View>: View {
    var title: String
    private let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            content
                .frame(minWidth: 120)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
