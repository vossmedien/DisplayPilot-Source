import RecorderAI
import RecorderCore
import SwiftUI

struct RecorderTranscriptSegmentRow: View {
    let original: TranscriptSegment
    let projectDurationMs: Int64
    let isEditable: Bool
    let onSeek: () -> Void
    let onSave: (TranscriptSegment) -> Void
    let onDelete: () -> Void
    @State var draft: TranscriptSegment
    @State private var startInputIsValid = true
    @State private var endInputIsValid = true
    @State private var showsDeleteConfirmation = false

    init(
        segment: TranscriptSegment,
        projectDurationMs: Int64,
        isEditable: Bool,
        onSeek: @escaping () -> Void,
        onSave: @escaping (TranscriptSegment) -> Void,
        onDelete: @escaping () -> Void
    ) {
        original = segment
        self.projectDurationMs = projectDurationMs
        self.isEditable = isEditable
        self.onSeek = onSeek
        self.onSave = onSave
        self.onDelete = onDelete
        _draft = State(initialValue: segment)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(action: onSeek) {
                    Label(timecode(draft.startMs), systemImage: "play.circle")
                        .monospacedDigit()
                }
                RecorderTimecodeField(
                    label: L10n.string("recorder.timecode.start", "Startzeit"),
                    milliseconds: $draft.startMs,
                    isInputValid: $startInputIsValid
                )
                    .disabled(!isEditable)
                Text("–")
                RecorderTimecodeField(
                    label: L10n.string("recorder.timecode.end", "Endzeit"),
                    milliseconds: $draft.endMs,
                    isInputValid: $endInputIsValid
                )
                    .disabled(!isEditable)
                if let confidence = draft.confidence {
                    Text("\(Int(confidence * 100)) %").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.string("common.save", "Sichern")) { onSave(draft) }
                    .disabled(!isEditable || !isValid || draft == original)
                Button(role: .destructive) { showsDeleteConfirmation = true } label: {
                    Image(systemName: "trash")
                }
                    .disabled(!isEditable)
                    .accessibilityLabel(L10n.string("recorder.ai.transcript.delete", "Transkriptsegment löschen"))
                    .accessibilityIdentifier("recorder-transcript-segment-delete")
                    .help(L10n.string("recorder.ai.transcript.delete", "Transkriptsegment löschen"))
            }
            TextField(L10n.string("recorder.ai.transcript.text", "Transkripttext"), text: $draft.text, axis: .vertical)
                .lineLimit(1...5)
                .disabled(!isEditable)
        }
        .padding(10)
        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(.quaternary) }
        .onChange(of: original) { _, value in draft = value }
        .confirmationDialog(
            L10n.string("recorder.ai.transcript.delete.title", "Transkriptsegment löschen?"),
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.string("common.delete", "Löschen"), role: .destructive, action: onDelete)
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L10n.string(
                "recorder.ai.transcript.delete.message",
                "Das Segment wird aus dem Projekt entfernt. Die Änderung kann über Rückgängig wiederhergestellt werden."
            ))
        }
    }

    var isValid: Bool {
        startInputIsValid && endInputIsValid &&
            draft.startMs >= 0 && draft.endMs > draft.startMs &&
            draft.endMs <= projectDurationMs &&
            !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func timecode(_ milliseconds: Int64) -> String {
        RecorderTimecode.format(milliseconds: milliseconds)
    }
}

struct RecorderChapterRow: View {
    let original: ChapterMarker
    let projectDurationMs: Int64
    let isEditable: Bool
    let canRegenerate: Bool
    let onSeek: () -> Void
    let onSave: (ChapterMarker) -> Void
    let onRegenerate: () -> Void
    let onDelete: () -> Void
    @State var draft: ChapterMarker
    @State private var startInputIsValid = true
    @State private var endInputIsValid = true
    @State private var showsDeleteConfirmation = false

    init(
        chapter: ChapterMarker,
        projectDurationMs: Int64,
        isEditable: Bool,
        canRegenerate: Bool,
        onSeek: @escaping () -> Void,
        onSave: @escaping (ChapterMarker) -> Void,
        onRegenerate: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        original = chapter
        self.projectDurationMs = projectDurationMs
        self.isEditable = isEditable
        self.canRegenerate = canRegenerate
        self.onSeek = onSeek
        self.onSave = onSave
        self.onRegenerate = onRegenerate
        self.onDelete = onDelete
        _draft = State(initialValue: chapter)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Button(action: onSeek) {
                    Label(timecode(draft.startMs), systemImage: "play.circle")
                        .monospacedDigit()
                }
                RecorderTimecodeField(
                    label: L10n.string("recorder.timecode.start", "Startzeit"),
                    milliseconds: $draft.startMs,
                    isInputValid: $startInputIsValid
                )
                    .disabled(!isEditable)
                Text("–")
                RecorderTimecodeField(
                    label: L10n.string("recorder.timecode.end", "Endzeit"),
                    milliseconds: $draft.endMs,
                    isInputValid: $endInputIsValid
                )
                    .disabled(!isEditable)
                Spacer()
                Button(L10n.string("recorder.ai.chapter.regenerate", "Abschnitt neu"), action: onRegenerate)
                    .disabled(!isEditable || !canRegenerate)
                Button(L10n.string("common.save", "Sichern")) { onSave(draft) }
                    .disabled(!isEditable || !isValid || draft == original)
                Button(role: .destructive) { showsDeleteConfirmation = true } label: {
                    Image(systemName: "trash")
                }
                    .disabled(!isEditable)
                    .accessibilityLabel(L10n.string("recorder.ai.chapter.delete", "Kapitel löschen"))
                    .accessibilityIdentifier("recorder-chapter-delete")
                    .help(L10n.string("recorder.ai.chapter.delete", "Kapitel löschen"))
            }
            TextField(L10n.string("recorder.ai.chapter.title", "Kapiteltitel"), text: $draft.title)
                .font(.headline)
                .disabled(!isEditable)
            TextField(L10n.string("recorder.ai.chapter.summary", "Zusammenfassung"), text: $draft.summary, axis: .vertical)
                .lineLimit(1...4)
                .disabled(!isEditable)
        }
        .padding(10)
        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(.quaternary) }
        .onChange(of: original) { _, value in draft = value }
        .confirmationDialog(
            L10n.string("recorder.ai.chapter.delete.title", "Kapitel löschen?"),
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.string("common.delete", "Löschen"), role: .destructive, action: onDelete)
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L10n.string(
                "recorder.ai.chapter.delete.message",
                "Das Kapitel wird aus dem Projekt entfernt. Die Änderung kann über Rückgängig wiederhergestellt werden."
            ))
        }
    }

    var isValid: Bool {
        startInputIsValid && endInputIsValid &&
            draft.startMs >= 0 && draft.endMs > draft.startMs &&
            draft.endMs <= projectDurationMs &&
            !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func timecode(_ milliseconds: Int64) -> String {
        RecorderTimecode.format(milliseconds: milliseconds)
    }
}

struct RecorderAICard<Content: View>: View {
    var title: String
    var icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.headline)
            content
        }
        .padding(16)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(.quaternary) }
    }
}
