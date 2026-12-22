@preconcurrency import ScreenCaptureKit
import AppKit
import AVFoundation
import Foundation
import RecorderAI
import RecorderCapture
import RecorderCore

enum RecorderCaptureDeviceDiscovery {
    static func microphones() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        ).devices
    }

    static func cameras() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .deskViewCamera, .external],
            mediaType: .video,
            position: .unspecified
        ).devices
    }
}

@MainActor
extension RecorderWorkspaceStore {
    func loadProjectsAndRecovery(selectsProject: Bool = true) async {
        let previousProjects = projects
        let previousSelectedProject = selectedProject
        do {
            let shouldReconcileRecovery = activeSession == nil && !editorStore.isDirty
            let scan = try await projectLibrary.scan(
                reconcileAbandonedCaptures: shouldReconcileRecovery
            )
            projects = scan.projects
            if !shouldReconcileRecovery {
                let priorReviewIDs = Set(
                    previousProjects.filter(\.recoveryCheckFailed).map(\.id)
                )
                for index in projects.indices where priorReviewIDs.contains(projects[index].id) {
                    projects[index].recoveryCheckFailed = true
                }
            }
            libraryWarningMessage = scan.unreadableProjectCount > 0
                ? L10n.format(
                    "recorder.library.unreadable",
                    "%lld Projektpakete konnten nicht gelesen werden. Die vorhandenen Dateien wurden nicht verändert.",
                    Int64(scan.unreadableProjectCount)
                )
                : nil

            let adjustedSelection = selectedProjectID.map({ id in projects.contains { $0.id == id } }) != true
            if adjustedSelection, selectsProject {
                selectedProjectID = projects.first?.id
            }

            // Setting a freshly stopped project ID can race the asynchronous
            // library scan. Open it deterministically after the item exists.
            // Likewise, reload a clean editor when retrying recovery produced
            // a newer durable project generation.
            if !adjustedSelection, let selectedProject {
                let selectedURL = selectedProject.url.standardizedFileURL
                let selectionChanged = editorStore.selectedProjectURL != selectedURL
                let durableProjectChanged = previousSelectedProject?.id == selectedProject.id
                    && previousSelectedProject != selectedProject
                if selectionChanged || (durableProjectChanged && !editorStore.isDirty) {
                    await openSelectedProject(
                        forceReload: durableProjectChanged,
                        clearsWorkspaceError: false
                    )
                }
            }
        } catch {
            libraryWarningMessage = L10n.string(
                "recorder.library.scanFailed",
                "Die Projektbibliothek konnte nicht aktualisiert werden. Vorhandene Dateien wurden nicht verändert."
            )
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }

    var selectedProject: RecorderProjectListItem? {
        projects.first { $0.id == selectedProjectID }
    }

    func moveProjectToTrash(projectID: UUID) async {
        guard canMoveProjectToTrash,
              let project = projects.first(where: { $0.id == projectID })
        else { return }
        isMovingProjectToTrash = true
        defer { isMovingProjectToTrash = false }
        errorMessage = nil
        statusMessage = nil
        do {
            projectOpenTask?.cancel()
            projectOpenTask = nil
            editorStore.cancelPendingLoad()
            if editorStore.selectedProjectURL == project.url.standardizedFileURL {
                try await editorStore.close()
            } else if editorStore.isDirty {
                try await editorStore.saveNow()
            }
            _ = try await projectLibrary.moveToTrash(project)
            await aiStore.refresh()
            await loadProjectsAndRecovery()
            statusMessage = L10n.string(
                "recorder.library.delete.completed",
                "Das Projekt wurde in den Papierkorb verschoben und kann dort wiederhergestellt werden."
            )
        } catch {
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            await loadProjectsAndRecovery()
        }
    }

    func openSelectedProject(
        forceReload: Bool = false,
        clearsWorkspaceError: Bool = true
    ) async {
        guard let project = selectedProject else { return }
        let openProjectID = editorStore.document?.manifest.projectID
        let switchesProject = openProjectID != nil && openProjectID != project.id
        if switchesProject, aiStore.jobState.isRunning {
            rejectProjectSwitch(
                openProjectID: openProjectID,
                message: L10n.string(
                    "recorder.library.aiJobActive",
                    "Beende oder brich den laufenden KI-Job ab, bevor du ein anderes Projekt öffnest."
                )
            )
            return
        }
        if switchesProject, exportStore.preventsProjectSwitch {
            rejectProjectSwitch(
                openProjectID: openProjectID,
                message: L10n.string(
                    "recorder.library.exportActive",
                    "Schließe den laufenden Export oder seine Wiederherstellung ab, bevor du ein anderes Projekt öffnest."
                )
            )
            return
        }
        if !forceReload,
           editorStore.selectedProjectURL == project.url.standardizedFileURL {
            exportStore.configure(
                projectID: project.id,
                projectTitle: project.title,
                preferredProfile: preferredExportProfile(for: editorStore.document)
            )
            await aiStore.refresh(
                project: editorStore.document,
                projectURL: editorStore.selectedProjectURL
            )
            return
        }
        do {
            try await editorStore.load(from: project.url)
            exportStore.configure(
                projectID: project.id,
                projectTitle: project.title,
                preferredProfile: preferredExportProfile(for: editorStore.document)
            )
            await aiStore.refresh(project: editorStore.document, projectURL: project.url)
            if clearsWorkspaceError { errorMessage = nil }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }

    private func preferredExportProfile(
        for document: RecorderProjectDocument?
    ) -> RecorderPreferredExportProfile {
        guard let document,
              let presetID = RecorderPresentationService.presetID(in: document),
              let preset = settingsStore.settings.recorder.presets.first(where: { $0.id == presetID })
        else { return settingsStore.settings.recorder.selectedPreset.preferredExportProfile }
        return preset.preferredExportProfile
    }

    private func rejectProjectSwitch(openProjectID: UUID?, message: String) {
        errorMessage = message
        if let openProjectID, projects.contains(where: { $0.id == openProjectID }) {
            selectedProjectID = openProjectID
        }
    }

    func refreshDevices() {
        let discoveredMicrophones = Self.deviceChoices(RecorderCaptureDeviceDiscovery.microphones())
        let discoveredCameras = Self.deviceChoices(RecorderCaptureDeviceDiscovery.cameras())
        if microphoneDevices != discoveredMicrophones {
            microphoneDevices = discoveredMicrophones
        }
        if cameraDevices != discoveredCameras {
            cameraDevices = discoveredCameras
        }
        if microphoneDeviceID.map({ selected in discoveredMicrophones.contains { $0.id == selected } }) != true {
            let defaultID = AVCaptureDevice.default(for: .audio)?.uniqueID
            microphoneDeviceID = defaultID.flatMap { id in
                discoveredMicrophones.contains { $0.id == id } ? id : nil
            } ?? discoveredMicrophones.first?.id
        }
        if cameraDeviceID.map({ selected in discoveredCameras.contains { $0.id == selected } }) != true {
            let defaultID = AVCaptureDevice.default(for: .video)?.uniqueID
            cameraDeviceID = defaultID.flatMap { id in
                discoveredCameras.contains { $0.id == id } ? id : nil
            } ?? discoveredCameras.first?.id
        }
    }

    private static func deviceChoices(_ devices: [AVCaptureDevice]) -> [RecorderDeviceChoice] {
        var seen = Set<String>()
        return devices.compactMap { device in
            guard seen.insert(device.uniqueID).inserted else { return nil }
            return RecorderDeviceChoice(id: device.uniqueID, name: device.localizedName)
        }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

}
