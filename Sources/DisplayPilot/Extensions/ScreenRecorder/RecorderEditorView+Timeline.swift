import AVKit
import RecorderCore
import SwiftUI

extension RecorderEditorView {
    func timeline(_ document: RecorderProjectDocument) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L10n.string("recorder.editor.timeline", "Timeline"), systemImage: "timeline.selection")
                    .font(.headline)
                derivativeStatus
                Spacer()
                Image(systemName: "minus.magnifyingglass")
                Slider(value: $timelineScale, in: 35...180).frame(width: 150)
                Image(systemName: "plus.magnifyingglass")
            }
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(document.manifest.timeline.tracks) { track in
                        timelineRow(track, durationMs: document.manifest.timeline.durationMs)
                    }
                }
            }
            .frame(minHeight: 165, idealHeight: 215, maxHeight: 260)
        }
        .padding(14)
    }

    func timelineRow(_ track: TimelineTrack, durationMs: Int64) -> some View {
        HStack(spacing: 8) {
            Label(track.name, systemImage: icon(track.type))
                .font(.caption)
                .frame(width: 115, alignment: .leading)
                .lineLimit(1)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 5).fill(.secondary.opacity(0.08))
                ForEach(track.clips) { clip in
                    Button {
                        let range = try? MillisecondRange(
                            startMs: clip.projectStartMs,
                            endMs: clip.projectEndMs
                        )
                        editor.select(clipIDs: [clip.id], timeRange: range)
                        editor.setPlayhead(clip.projectStartMs)
                        preview.seek(to: clip.projectStartMs)
                    } label: {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(editor.selection.clipIDs.contains(clip.id) ? Color.accentColor : color(track.type))
                            .overlay {
                                if let waveform = preview.waveforms[clip.sourceReferenceID],
                                   track.type == .systemAudio || track.type == .microphone {
                                    RecorderWaveformShape(
                                        envelope: waveform,
                                        sourceRange: clip.sourceRange,
                                        gainDecibels: clip.audio.gainDecibels,
                                        isMuted: track.isMuted || clip.audio.isMuted,
                                        fadeInMs: clip.audio.fadeInMs,
                                        fadeOutMs: clip.audio.fadeOutMs
                                    )
                                    .stroke(.white.opacity(0.78), lineWidth: 1)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 3)
                                }
                            }
                            .overlay(alignment: .leading) {
                                Text(timecode(clip.durationMs))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                            }
                    }
                    .buttonStyle(.plain)
                    .frame(width: max(CGFloat(clip.durationMs) / 1_000 * CGFloat(timelineScale), 28), height: 34)
                    .offset(x: CGFloat(clip.projectStartMs) / 1_000 * CGFloat(timelineScale))
                    .accessibilityLabel("\(track.name), \(timecode(clip.projectStartMs))")
                }
            }
            .frame(
                width: max(CGFloat(durationMs) / 1_000 * CGFloat(timelineScale), 480),
                height: 38
            )
        }
    }

    @ViewBuilder
    var derivativeStatus: some View {
        switch preview.proxyState {
        case .idle:
            EmptyView()
        case .preparing:
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text(L10n.string("recorder.preview.proxy.preparing", "Proxy wird erstellt"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        case .ready:
            Label(
                L10n.string("recorder.preview.proxy.ready", "Proxy aktiv"),
                systemImage: "bolt.fill"
            )
            .font(.caption)
            .foregroundStyle(.green)
        case .sourceFallback:
            Label(
                L10n.string("recorder.preview.proxy.fallback", "Direktvorschau"),
                systemImage: "exclamationmark.triangle"
            )
            .font(.caption)
            .foregroundStyle(.orange)
            .help(preview.proxyErrorMessage ?? L10n.string(
                "recorder.preview.proxy.fallback.help",
                "Der Proxy ist nicht verfügbar; die Vorschau verwendet die Originalmedien."
            ))
        }

        if preview.isPreparingWaveforms {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text(L10n.string("recorder.waveform.preparing", "Wellenformen"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if let waveformErrorMessage = preview.waveformErrorMessage {
            Image(systemName: "waveform.badge.exclamationmark")
                .foregroundStyle(.orange)
                .help(waveformErrorMessage)
                .accessibilityLabel(L10n.string(
                    "recorder.waveform.unavailable",
                    "Wellenformen nicht verfügbar"
                ))
        }
    }

}

private struct RecorderWaveformShape: Shape {
    let envelope: RecorderWaveformEnvelope
    let sourceRange: MillisecondRange
    let gainDecibels: Double
    let isMuted: Bool
    let fadeInMs: Int64
    let fadeOutMs: Int64

    func path(in rect: CGRect) -> Path {
        guard rect.width > 0,
              rect.height > 0,
              !envelope.peakAmplitudes.isEmpty,
              sourceRange.durationMs > 0
        else { return Path() }

        let columns = min(max(Int((rect.width / 2).rounded(.up)), 1), 4_096)
        let centerY = rect.midY
        let maximumAmplitude = rect.height * 0.48
        let gain = isMuted ? 0 : min(max(pow(10, gainDecibels / 20), 0), 4)
        var path = Path()

        for column in 0 ..< columns {
            let lowerFraction = Double(column) / Double(columns)
            let upperFraction = Double(column + 1) / Double(columns)
            let sourceStartMs = sourceRange.startMs
                + Int64((Double(sourceRange.durationMs) * lowerFraction).rounded(.down))
            let sourceEndMs = sourceRange.startMs
                + Int64((Double(sourceRange.durationMs) * upperFraction).rounded(.up))
            let firstIndex = min(
                max(Int(sourceStartMs / envelope.sampleIntervalMs), 0),
                envelope.peakAmplitudes.count - 1
            )
            let lastIndex = min(
                max(Int(sourceEndMs / envelope.sampleIntervalMs), firstIndex),
                envelope.peakAmplitudes.count - 1
            )
            var peak: Float = 0
            for index in firstIndex ... lastIndex {
                peak = max(peak, envelope.peakAmplitudes[index])
            }

            let clipTimeMs = Int64(
                (Double(sourceRange.durationMs) * (lowerFraction + upperFraction) / 2).rounded()
            )
            var fade = 1.0
            if fadeInMs > 0, clipTimeMs < fadeInMs {
                fade = min(fade, Double(clipTimeMs) / Double(fadeInMs))
            }
            let remainingMs = sourceRange.durationMs - clipTimeMs
            if fadeOutMs > 0, remainingMs < fadeOutMs {
                fade = min(fade, Double(max(remainingMs, 0)) / Double(fadeOutMs))
            }
            let amplitude = maximumAmplitude * CGFloat(min(Double(peak) * gain * fade, 1))
            let x = rect.minX + rect.width * CGFloat(
                (Double(column) + 0.5) / Double(columns)
            )
            path.move(to: CGPoint(x: x, y: centerY - amplitude))
            path.addLine(to: CGPoint(x: x, y: centerY + amplitude))
        }
        return path
    }
}
