import AppKit
import RecorderCapture
import SwiftUI

struct RecorderSetupView: View {
    @ObservedObject var store: RecorderWorkspaceStore
    @ObservedObject private var settingsStore: DisplayPilotSettingsStore
    @State private var showsDiscardConfirmation = false

    init(store: RecorderWorkspaceStore) {
        self.store = store
        settingsStore = store.settingsStore
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("recorder.record.title", "Neue Aufnahme"))
                        .font(.largeTitle.bold())
                    Text(L10n.string("recorder.record.subtitle", "Quelle und optionale Spuren bewusst auswählen."))
                        .foregroundStyle(.secondary)
                }

                RecorderCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(L10n.string("recorder.source.title", "Aufnahmequelle"), systemImage: "rectangle.on.rectangle")
                            .font(.headline)
                        Picker("", selection: $store.sourceMode) {
                            ForEach(RecorderSourceMode.allCases) { mode in
                                Label(mode.title, systemImage: mode.systemImage).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .disabled(store.sessionState.isCapturing)

                        HStack {
                            if let source = store.selectedSource {
                                Label(source.title, systemImage: source.mode.systemImage)
                                    .lineLimit(2)
                            } else {
                                Text(L10n.string("recorder.source.none", "Noch keine Quelle ausgewählt"))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                Task { await store.selectSource() }
                            } label: {
                                Label(L10n.string("recorder.source.choose", "Quelle wählen"), systemImage: "viewfinder")
                            }
                            .disabled(store.sessionState.isCapturing || store.sessionState == .selectingSource)
                        }
                    }
                }
                .disabled(store.sessionState.isCapturing || !store.allows(.createRecording))

                RecorderCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(
                            L10n.string("recorder.preset.title", "Darstellungs-Preset"),
                            systemImage: "rectangle.inset.filled.and.person.filled"
                        )
                        .font(.headline)
                        Picker(
                            L10n.string("recorder.preset.choose", "Preset"),
                            selection: Binding(
                                get: { settingsStore.settings.recorder.selectedPresetID },
                                set: { selectedID in
                                    settingsStore.updateRecorderSettings { $0.selectedPresetID = selectedID }
                                }
                            )
                        ) {
                            ForEach(settingsStore.settings.recorder.presets) { preset in
                                Text(preset.name).tag(preset.id)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 340)

                        let preset = settingsStore.settings.recorder.selectedPreset
                        HStack(spacing: 16) {
                            Label(
                                L10n.format("recorder.preset.padding", "Innenabstand %.0f %%", preset.paddingFraction * 100),
                                systemImage: "arrow.down.right.and.arrow.up.left"
                            )
                            Label(
                                L10n.format("recorder.preset.zoom", "Basiszoom %.2f×", preset.baseZoomScale),
                                systemImage: "plus.magnifyingglass"
                            )
                            Label(
                                preset.preferredExportProfile.title,
                                systemImage: "square.and.arrow.up"
                            )
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(L10n.string(
                            "recorder.preset.detail",
                            "Wird nicht-destruktiv als Projektmetadaten angelegt und kann später im Editor gewechselt werden."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .disabled(store.sessionState.isCapturing || !store.allows(.createRecording))

                RecorderCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(L10n.string("recorder.quality.title", "Bild und Qualität"), systemImage: "slider.horizontal.3")
                            .font(.headline)
                        HStack(spacing: 14) {
                            RecorderPickerField(title: L10n.string("recorder.resolution", "Auflösung")) {
                                Picker("", selection: $store.outputResolution) {
                                    ForEach(CaptureOutputResolution.allCases, id: \.rawValue) { value in
                                        Text(resolutionTitle(value)).tag(value)
                                    }
                                }
                                .labelsHidden()
                            }
                            RecorderPickerField(title: L10n.string("recorder.framerate", "Bildrate")) {
                                Picker("", selection: $store.frameRate) {
                                    ForEach(CaptureFrameRate.allCases, id: \.rawValue) { value in
                                        Text(frameRateTitle(value)).tag(value)
                                    }
                                }
                                .labelsHidden()
                            }
                            RecorderPickerField(title: L10n.string("recorder.codec", "Codec")) {
                                Picker("", selection: $store.codec) {
                                    Text("H.264").tag(CaptureVideoCodec.h264)
                                    Text("HEVC").tag(CaptureVideoCodec.hevc)
                                }
                                .labelsHidden()
                            }
                            RecorderPickerField(title: L10n.string("recorder.quality", "Qualität")) {
                                Picker("", selection: $store.qualityChoice) {
                                    Text(L10n.string("recorder.quality.compact", "Kompakt")).tag(RecorderCaptureQualityChoice.compact)
                                    Text(L10n.string("recorder.quality.balanced", "Ausgewogen")).tag(RecorderCaptureQualityChoice.balanced)
                                    Text(L10n.string("recorder.quality.high", "Hoch")).tag(RecorderCaptureQualityChoice.high)
                                    Text(L10n.string("recorder.quality.custom", "Benutzerdefiniert")).tag(RecorderCaptureQualityChoice.custom)
                                }
                                .labelsHidden()
                            }
                        }
                        if store.qualityChoice == .custom {
                            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                                GridRow {
                                    Text(L10n.string("recorder.quality.videoBitRate", "Video-Bitrate"))
                                    Stepper(
                                        "\(store.customQuality.videoBitRateMbps) Mbit/s",
                                        value: $store.customQuality.videoBitRateMbps,
                                        in: 1...200
                                    )
                                }
                                GridRow {
                                    Text(L10n.string("recorder.quality.audioBitRate", "Audio-Bitrate"))
                                    Stepper(
                                        "\(store.customQuality.audioBitRateKbps) kbit/s",
                                        value: $store.customQuality.audioBitRateKbps,
                                        in: 32...512,
                                        step: 32
                                    )
                                }
                                GridRow {
                                    Text(L10n.string("recorder.quality.keyFrameInterval", "Keyframe-Intervall"))
                                    Stepper(
                                        L10n.format(
                                            "recorder.quality.keyFrameInterval.seconds",
                                            "%d Sekunden",
                                            store.customQuality.keyFrameIntervalSeconds
                                        ),
                                        value: $store.customQuality.keyFrameIntervalSeconds,
                                        in: 1...10
                                    )
                                }
                            }
                            .font(.caption)
                            .padding(10)
                            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .disabled(store.sessionState.isCapturing || !store.allows(.createRecording))

                RecorderCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(L10n.string("recorder.tracks.title", "Optionale Spuren"), systemImage: "waveform.path.ecg.rectangle")
                            .font(.headline)
                        Toggle(L10n.string("recorder.systemAudio", "Systemaudio aufnehmen"), isOn: $store.capturesSystemAudio)
                        Toggle(
                            L10n.string("recorder.microphone", "Mikrofon aufnehmen"),
                            isOn: Binding(
                                get: { store.capturesMicrophone },
                                set: { store.setMicrophoneCaptureEnabled($0) }
                            )
                        )
                        if store.capturesMicrophone {
                            mediaPermissionRow(
                                kind: .microphone,
                                state: store.microphonePermissionState,
                                isRequesting: store.isRequestingMicrophonePermission
                            ) {
                                Task { await store.requestMicrophonePermission() }
                            }
                            if store.microphonePermissionState == .granted {
                                if store.microphoneDevices.isEmpty {
                                    unavailableDeviceRow(
                                        icon: "mic.slash",
                                        message: L10n.string(
                                            "recorder.microphone.deviceUnavailable",
                                            "Kein verfügbares Mikrofon erkannt."
                                        )
                                    )
                                } else {
                                    devicePicker(
                                        title: L10n.string("recorder.microphone.device", "Mikrofon"),
                                        selection: $store.microphoneDeviceID,
                                        devices: store.microphoneDevices
                                    )
                                }
                            }
                        }
                        Toggle(
                            L10n.string("recorder.camera", "Kamera als eigene Spur aufnehmen"),
                            isOn: Binding(
                                get: { store.capturesCamera },
                                set: { store.setCameraCaptureEnabled($0) }
                            )
                        )
                        if store.capturesCamera {
                            mediaPermissionRow(
                                kind: .camera,
                                state: store.cameraPermissionState,
                                isRequesting: store.isRequestingCameraPermission
                            ) {
                                Task { await store.requestCameraPermission() }
                            }
                            if store.cameraPermissionState == .granted {
                                if store.cameraDevices.isEmpty {
                                    unavailableDeviceRow(
                                        icon: "video.slash",
                                        message: L10n.string(
                                            "recorder.camera.deviceUnavailable",
                                            "Keine verfügbare Kamera erkannt."
                                        )
                                    )
                                } else {
                                    devicePicker(
                                        title: L10n.string("recorder.camera.device", "Kamera"),
                                        selection: $store.cameraDeviceID,
                                        devices: store.cameraDevices
                                    )
                                }
                            }
                            RecorderCameraPreview(
                                deviceID: store.cameraDeviceID,
                                permissionState: store.cameraPermissionState,
                                isActive: !store.sessionState.isCapturing
                            )
                                .padding(.leading, 22)
                        }
                        Toggle(
                            L10n.string("recorder.cursor.metadata", "Cursor-Ereignisse separat erfassen"),
                            isOn: Binding(
                                get: { store.recordsCursorEvents },
                                set: { store.setCursorEventCaptureEnabled($0) }
                            )
                        )
                        if store.recordsCursorEvents {
                            mediaPermissionRow(
                                kind: .inputMonitoring,
                                state: store.inputMonitoringPermissionState,
                                isRequesting: false
                            ) {
                                store.requestRecorderInputMonitoringPermission()
                            }
                            if store.inputMonitoringPermissionState != .granted {
                                Label(
                                    L10n.string(
                                        "recorder.cursor.embeddedFallback",
                                        "Ohne Eingabeüberwachung zeichnet ScreenCaptureKit Cursor und Klicks direkt ins Video ein; die Bildschirmaufnahme bleibt verfügbar."
                                    ),
                                    systemImage: "cursorarrow.rays"
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.leading, 22)
                            }
                        }
                        Text(L10n.string(
                            "recorder.tracks.privacy",
                            "Mikrofon, Kamera und Eingabehilfen werden erst beim Aktivieren der jeweiligen Funktion angefragt."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .disabled(store.sessionState.isCapturing || !store.allows(.createRecording))

                if let error = store.errorMessage {
                    StatusMessageView(message: error, style: .error)
                } else if let status = store.statusMessage {
                    StatusMessageView(message: status, style: .info)
                }
                if !store.allows(.createRecording) {
                    StatusMessageView(
                        message: L10n.string(
                            "recorder.license.recordingBlocked",
                            "Nach Trial-Ablauf bleiben vorhandene Projekte les- und exportierbar. Für eine neue Aufnahme ist eine aktive Lizenz erforderlich."
                        ),
                        style: .warning,
                        showsCopyButton: false
                    )
                }

                HStack {
                    Spacer()
                    if store.canCancelRecording {
                        Button(role: .destructive) {
                            if store.requiresRecordingDiscardConfirmation {
                                showsDiscardConfirmation = true
                            } else {
                                Task { await store.cancelRecording() }
                            }
                        } label: {
                            Text(L10n.string("common.cancel", "Abbrechen"))
                        }
                        .accessibilityIdentifier("recorder-cancel")
                    }
                    Button {
                        Task { await store.startRecording() }
                    } label: {
                        Label(L10n.string("recorder.start", "Aufnahme starten"), systemImage: "record.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!store.canStart || store.sessionState.isCapturing)
                }
            }
            .padding(30)
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .task {
            store.refreshOptionalMediaPermissions()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                if !store.sessionState.isCapturing,
                   store.capturesMicrophone || store.capturesCamera {
                    store.refreshOptionalMediaPermissions()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshOptionalMediaPermissions()
        }
        .onChange(of: store.sourceMode) { _, _ in
            store.reconcileSelectedSourceWithMode()
        }
        .confirmationDialog(
            L10n.string("recorder.discard.title", "Aufnahme verwerfen?"),
            isPresented: $showsDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                L10n.string("recorder.discard.confirm", "Aufnahme verwerfen"),
                role: .destructive
            ) {
                Task { await store.cancelRecording() }
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L10n.string(
                "recorder.discard.message",
                "Die laufende Aufnahme wird beendet. Bereits sicherbare Segmente bleiben nur erhalten, wenn der Recorder eine Wiederherstellung benötigt."
            ))
        }
    }

}
