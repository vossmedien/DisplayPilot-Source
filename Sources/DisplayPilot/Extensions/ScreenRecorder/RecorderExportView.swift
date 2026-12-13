import RecorderExport
import RecorderCore
import SwiftUI

struct RecorderExportView: View {
    @ObservedObject var workspace: RecorderWorkspaceStore
    @ObservedObject var export: RecorderExportStore
    @ObservedObject private var settingsStore: DisplayPilotSettingsStore

    init(workspace: RecorderWorkspaceStore) {
        self.workspace = workspace
        export = workspace.exportStore
        settingsStore = workspace.settingsStore
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("recorder.export.title", "Export"))
                        .font(.largeTitle.bold())
                    Text(L10n.string(
                        "recorder.export.subtitle",
                        "Die Vorschau und alle Exporte verwenden dieselbe validierte Projekt-Timeline."
                    ))
                    .foregroundStyle(.secondary)
                }

                if let document = workspace.editorStore.document,
                   let bundleURL = workspace.editorStore.selectedProjectURL {
                    metadataCard(document: document)
                    outputProfileCard
                    if export.outputProfile == .gif {
                        gifCard(document: document, bundleURL: bundleURL)
                    } else {
                        mediaCard(document: document, bundleURL: bundleURL)
                    }
                    webVTTCard(document: document)
                    packageCard(document: document, bundleURL: bundleURL)
                    statusCard
                } else {
                    ContentUnavailableView(
                        L10n.string("recorder.export.noProject", "Kein Projekt geöffnet"),
                        systemImage: "square.and.arrow.up",
                        description: Text(L10n.string("recorder.export.noProject.detail", "Öffne zuerst ein lokales Aufnahmeprojekt."))
                    )
                    .frame(maxWidth: .infinity, minHeight: 340)
                }
            }
            .padding(30)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .task { await workspace.openSelectedProject() }
    }

    private var outputProfileCard: some View {
        RecorderExportCard(
            title: L10n.string("recorder.export.profile", "Ausgabeprofil"),
            icon: "slider.horizontal.3"
        ) {
            Picker(L10n.string("recorder.export.profile", "Ausgabeprofil"), selection: $export.outputProfile) {
                Text("MP4").tag(RecorderPreferredExportProfile.mp4)
                Text("MOV").tag(RecorderPreferredExportProfile.mov)
                Text("GIF").tag(RecorderPreferredExportProfile.gif)
            }
            .pickerStyle(.segmented)
            .disabled(export.phase.isRunning || export.isChoosingDestination)
            .accessibilityIdentifier("recorder-export-profile")
        }
    }

    private func metadataCard(document: RecorderProjectDocument) -> some View {
        RecorderExportCard(title: L10n.string("recorder.export.metadata", "Veröffentlichungsdaten"), icon: "text.document") {
            TextField(L10n.string("recorder.export.videoTitle", "Titel"), text: $export.title)
            TextField(
                L10n.string("recorder.export.description", "Beschreibung"),
                text: $export.videoDescription,
                axis: .vertical
            )
            .lineLimit(3...7)
            HStack {
                LabeledContent(L10n.string("recorder.export.language", "Sprache")) {
                    TextField("de-DE", text: $export.language).frame(width: 120)
                }
                LabeledContent(L10n.string("recorder.export.revision", "Revision")) {
                    Stepper(value: $export.revision, in: 1...999) {
                        Text("\(export.revision)").monospacedDigit()
                    }
                    .frame(width: 110)
                }
                Spacer()
                Text("\(timecode(document.manifest.timeline.durationMs)) · \(document.manifest.source.sourceWidth)×\(document.manifest.source.sourceHeight)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .disabled(export.phase.isRunning || export.isChoosingDestination)
        }
        .disabled(export.phase.isRunning || export.isChoosingDestination)
    }

    private func mediaCard(document: RecorderProjectDocument, bundleURL: URL) -> some View {
        RecorderExportCard(title: L10n.string("recorder.export.media", "Videodatei"), icon: "film") {
            Text(export.outputProfile == .mp4 ? "MP4 · H.264/AAC · Fast Start" : "MOV · HEVC/AAC")
                .font(.headline)
            Text(export.format == .mp4H264AAC
                 ? L10n.string("recorder.export.mp4.detail", "Universelles Streamingformat; Video- und Audiocodec sowie Fast-Start-Atomreihenfolge werden nach dem Export geprüft.")
                 : L10n.string("recorder.export.mov.detail", "Optionaler lokaler HEVC-Export mit AAC-Audio."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle(
                L10n.string("recorder.export.captions.burnIn", "Untertitel ins Video einbrennen"),
                isOn: $export.burnsInCaptions
            )
            .disabled(document.transcript.segments.isEmpty || export.phase.isRunning)
            Text(document.transcript.segments.isEmpty
                 ? L10n.string(
                    "recorder.export.captions.missing",
                    "Zum Einbrennen wird zuerst ein bearbeitetes Transkript benötigt."
                 )
                 : L10n.string(
                    "recorder.export.captions.detail",
                    "Gilt für die Videodatei und video.mp4 im .dpvideo-Paket; die editierbare WebVTT-Spur bleibt zusätzlich enthalten."
                 ))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button {
                    Task {
                        await export.exportMedia(
                            document: document,
                            bundleURL: bundleURL,
                            suggestedName: workspace.selectedProject?.title ?? export.title
                        )
                    }
                } label: {
                    Label(L10n.string("recorder.export.chooseDestination", "Videodatei exportieren …"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!export.canStartExport)
            }
        }
    }

    private func gifCard(document: RecorderProjectDocument, bundleURL: URL) -> some View {
        RecorderExportCard(title: L10n.string("recorder.gif.title", "Animiertes GIF"), icon: "photo.stack") {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                GridRow {
                    Text(L10n.string("recorder.gif.width", "Breite"))
                    Picker("", selection: gifBinding(\.width)) {
                        ForEach([480, 640, 800, 960, 1_280, 1_600, 1_920], id: \.self) { width in
                            Text("\(width) px").tag(width)
                        }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text(L10n.string("recorder.gif.fps", "Bildrate"))
                    Stepper(value: gifBinding(\.framesPerSecond), in: 4...30) {
                        Text("\(settingsStore.settings.recorder.gif.framesPerSecond) fps")
                            .monospacedDigit()
                    }
                }
                GridRow {
                    Text(L10n.string("recorder.gif.duration", "Maximale Dauer"))
                    Stepper(value: gifBinding(\.maximumDurationSeconds), in: 1...60, step: 1) {
                        Text("\(settingsStore.settings.recorder.gif.maximumDurationSeconds, specifier: "%.0f") s")
                            .monospacedDigit()
                    }
                }
                GridRow {
                    Text(L10n.string("recorder.gif.quality", "Qualität"))
                    HStack {
                        Slider(value: gifBinding(\.quality), in: 0.2...1)
                        Text("\(Int(settingsStore.settings.recorder.gif.quality * 100)) %")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
            .disabled(export.phase.isRunning || export.isChoosingDestination)

            if let plan = gifPlan(document) {
                LabeledContent(L10n.string("recorder.gif.range", "Timeline-Bereich")) {
                    Text("\(timecode(plan.range.startMs)) – \(timecode(plan.range.endMs))")
                        .monospacedDigit()
                }
                LabeledContent(L10n.string("recorder.gif.frames", "Ausgabe")) {
                    Text("\(plan.outputWidth)×\(plan.outputHeight) · \(plan.frameCount) Frames")
                        .monospacedDigit()
                }
                LabeledContent(L10n.string("recorder.gif.estimatedSize", "Erwartete Größe")) {
                    Text("ca. \(ByteCountFormatter.string(fromByteCount: plan.estimatedByteCount, countStyle: .file))")
                }
                Text(workspace.editorStore.selection.timeRange == nil
                     ? L10n.string(
                        "recorder.gif.range.playhead",
                        "Ohne Timeline-Auswahl beginnt das GIF am Abspielkopf."
                     )
                     : L10n.string(
                        "recorder.gif.range.selection",
                        "Die aktuelle Timeline-Auswahl wird exportiert."
                     ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(plan.warnings, id: \.self) { warning in
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                HStack {
                    Spacer()
                    Button {
                        Task {
                            await export.exportGIF(
                                document: document,
                                bundleURL: bundleURL,
                                suggestedName: workspace.selectedProject?.title ?? export.title,
                                plan: plan
                            )
                        }
                    } label: {
                        Label(L10n.string("recorder.gif.export", "GIF exportieren …"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!export.canStartExport)
                    .accessibilityIdentifier("recorder-gif-export")
                }
            }
        }
    }

    private func gifPlan(_ document: RecorderProjectDocument) -> RecorderGIFExportPlan? {
        try? RecorderGIFExportPlan.make(
            document: document,
            selection: workspace.editorStore.selection.timeRange,
            playheadMs: workspace.editorStore.playheadMs,
            settings: settingsStore.settings.recorder.gif
        )
    }
    private func gifBinding<Value>(
        _ keyPath: WritableKeyPath<RecorderGIFSettings, Value>
    ) -> Binding<Value> {
        Binding(
            get: { settingsStore.settings.recorder.gif[keyPath: keyPath] },
            set: { value in
                settingsStore.updateRecorderSettings { $0.gif[keyPath: keyPath] = value }
            }
        )
    }

    private func packageCard(document: RecorderProjectDocument, bundleURL: URL) -> some View {
        RecorderExportCard(title: L10n.string("recorder.export.package", "Portables .dpvideo-Paket"), icon: "shippingbox") {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
                packageRow("manifest.json", L10n.string("recorder.export.package.manifest", "Version, stabile Video-ID, Revision und Dateireferenzen"))
                packageRow("video.mp4", L10n.string("recorder.export.package.video", "Gerendertes H.264/AAC-Video; keine Rohspuren"))
                packageRow("transcript.json · chapters.json", L10n.string("recorder.export.package.text", "Editierbare Zeitdaten und Provenance"))
                packageRow("captions.<sprache>.vtt · chapters.vtt", L10n.string("recorder.export.package.vtt", "WebVTT für Player und Kapitel"))
                packageRow("poster.jpg · thumbnails/", L10n.string("recorder.export.package.images", "Echte Frames aus dem finalen Export"))
                packageRow("checksums.json", L10n.string("recorder.export.package.checksums", "SHA-256 für jede Nutzdatei"))
            }
            Text(L10n.string(
                "recorder.export.package.privacy",
                "Das editierbare .displaypilotproject, Bildschirm-Rohsegmente und getrennte Audiospuren werden niemals in das Hub-Paket aufgenommen."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button {
                    Task {
                        await export.exportPortablePackage(
                            document: document,
                            bundleURL: bundleURL,
                            suggestedName: workspace.selectedProject?.title ?? export.title
                        )
                    }
                } label: {
                    Label(L10n.string("recorder.export.package.create", ".dpvideo erzeugen …"), systemImage: "shippingbox.and.arrow.backward")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!export.canStartExport || export.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    @ViewBuilder
    private var statusCard: some View {
        switch export.phase {
        case .idle:
            EmptyView()
        case .recovering:
            ProgressView(L10n.string(
                "recorder.export.recovery.checking",
                "Unterbrochener Export wird sicher geprüft …"
            ))
        case .rendering:
            exportProgressView(label: L10n.string("recorder.export.rendering", "Video wird gerendert"))
            StatusMessageView(
                message: L10n.string("recorder.export.rendering", "Video wird im Hintergrund gerendert …"),
                style: .info
            )
            cancelButton
        case .packaging:
            exportProgressView(label: L10n.string("recorder.export.packaging", "Videopaket wird erzeugt"))
            StatusMessageView(
                message: L10n.string("recorder.export.packaging", "Thumbnails, VTT, Checksummen und ZIP werden erzeugt …"),
                style: .info
            )
            cancelButton
        case .completed:
            if let result = export.result {
                RecorderExportCard(title: L10n.string("recorder.export.completed", "Export verifiziert"), icon: "checkmark.seal.fill") {
                    LabeledContent(L10n.string("recorder.export.size", "Größe")) {
                        Text(ByteCountFormatter.string(fromByteCount: result.byteCount, countStyle: .file))
                    }
                    LabeledContent("SHA-256") {
                        Text(result.sha256).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    if let videoID = result.videoID {
                        LabeledContent("Video-ID") {
                            Text(videoID.uuidString.lowercased()).font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                    HStack {
                        if export.canOpenResult {
                            Button(L10n.string("recorder.export.open", "Öffnen")) { export.openResult() }
                        }
                        Button(L10n.string("recorder.export.reveal", "Im Finder zeigen")) { export.revealResult() }
                        Button(L10n.string("common.done", "Fertig")) { export.resetResult() }
                        if export.hasPendingRecoveryFailure {
                            Button(L10n.string(
                                "recorder.export.recovery.retry",
                                "Wiederherstellung erneut prüfen"
                            )) { export.retryRecovery() }
                        }
                    }
                    if let error = export.resultActionError {
                        StatusMessageView(message: error, style: .error)
                    }
                }
            }
        case .cancelled:
            StatusMessageView(message: L10n.string("recorder.export.cancelled", "Export abgebrochen; vorhandene Zieldateien blieben unverändert."), style: .warning)
        case .failed(let message):
            StatusMessageView(message: message, style: .error)
            if export.hasPendingRecoveryFailure {
                HStack {
                    Spacer()
                    Button(L10n.string(
                        "recorder.export.recovery.retry",
                        "Wiederherstellung erneut prüfen"
                    )) { export.retryRecovery() }
                }
            }
        }
    }

    private var cancelButton: some View {
        HStack {
            Spacer()
            Button(role: .destructive) { export.cancel() } label: {
                Text(L10n.string("common.cancel", "Abbrechen"))
            }
        }
    }

    private func exportProgressView(label: String) -> some View {
        HStack(spacing: 12) {
            ProgressView(value: export.progressFraction, total: 1)
                .accessibilityLabel(label)
                .accessibilityValue(progressPercent)
            Text(progressPercent)
                .font(.caption.monospacedDigit())
                .frame(width: 46, alignment: .trailing)
        }
    }

    private var progressPercent: String {
        "\(Int((export.progressFraction * 100).rounded())) %"
    }

    private func packageRow(_ file: String, _ description: String) -> some View {
        GridRow {
            Text(file).font(.caption.monospaced()).foregroundStyle(.primary)
            Text(description).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func timecode(_ milliseconds: Int64) -> String {
        let seconds = max(milliseconds, 0) / 1_000
        return String(format: "%02lld:%02lld", seconds / 60, seconds % 60)
    }
}

struct RecorderExportCard<Content: View>: View {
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
