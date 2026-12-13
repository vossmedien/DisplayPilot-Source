@preconcurrency import ScreenCaptureKit
import AppKit
import Foundation

struct RecorderContentSelection {
    var filter: SCContentFilter
    var summary: String
    var windowID: UInt32?
    var displayID: UInt32?
}

struct RecorderNativeFallbackChoice {
    var contentID: UInt32
    var title: String
}

enum RecorderContentPickerError: LocalizedError, Equatable {
    case alreadyPresented
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .alreadyPresented:
            L10n.string("recorder.picker.alreadyPresented", "Die Quellenauswahl ist bereits geöffnet.")
        case .cancelled:
            L10n.string("recorder.picker.cancelled", "Die Quellenauswahl wurde abgebrochen.")
        case .failed:
            L10n.string("recorder.picker.failed", "Die systemkonforme Quellenauswahl konnte nicht geöffnet werden.")
        }
    }
}

@MainActor
final class RecorderContentPicker: NSObject, @preconcurrency SCContentSharingPickerObserver {
    private var continuation: CheckedContinuation<RecorderContentSelection, Error>?
    private var activeMode: RecorderSourceMode?
    private var fallbackTask: Task<Void, Never>?
    private var isNativeFallbackPresented = false
    private let picker = SCContentSharingPicker.shared

    override init() {
        super.init()
        picker.maximumStreamCount = 1
        picker.add(self)
        // Keep the singleton active so its asynchronous Control Center registration wins the first-use race.
        picker.isActive = true
    }

    func pick(mode: RecorderSourceMode) async throws -> RecorderContentSelection {
        guard continuation == nil else { throw RecorderContentPickerError.alreadyPresented }
        guard mode == .window || mode == .display else {
            throw RecorderWorkspaceError.sourceUnavailable
        }
        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = mode == .window ? .singleWindow : .singleDisplay
        configuration.allowsChangingSelectedContent = false
        configuration.excludedWindowIDs = NSApp.windows
            .filter { $0.isVisible || $0.identifier != nil }
            .map(\.windowNumber)
            .filter { $0 > 0 }
        configuration.excludedBundleIDs = [Bundle.main.bundleIdentifier].compactMap { $0 }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                activeMode = mode
                isNativeFallbackPresented = false
                picker.defaultConfiguration = configuration
                guard self.continuation != nil, !Task.isCancelled else {
                    cancel()
                    return
                }
                Task { @MainActor [weak self] in
                    guard let self, self.continuation != nil else { return }
                    // Re-register after promoting the recorder from its normal accessory policy.
                    self.picker.isActive = false
                    await Task.yield()
                    self.picker.isActive = true
                    await Task.yield()
                    // The mode is already constrained by allowedPickerModes.
                    self.picker.present()
                    self.fallbackTask?.cancel()
                    self.fallbackTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(4))
                        guard !Task.isCancelled,
                              let self,
                              self.continuation != nil
                        else { return }
                        // Recover from a silent system picker with a native list backed by the same API.
                        self.isNativeFallbackPresented = true
                        self.picker.isActive = false
                        await self.presentNativeFallback(mode: mode)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel() }
        }
    }

    func cancel() {
        finish(.failure(RecorderContentPickerError.cancelled))
    }

    func contentSharingPicker(
        _ picker: SCContentSharingPicker,
        didCancelFor stream: SCStream?
    ) {
        guard !isNativeFallbackPresented else { return }
        finish(.failure(RecorderContentPickerError.cancelled))
    }

    func contentSharingPicker(
        _ picker: SCContentSharingPicker,
        didUpdateWith filter: SCContentFilter,
        for stream: SCStream?
    ) {
        guard !isNativeFallbackPresented else { return }
        guard let activeMode else {
            finish(.failure(RecorderContentPickerError.failed("missing-mode")))
            return
        }
        switch activeMode {
        case .window:
            guard filter.includedWindows.count == 1,
                  let window = filter.includedWindows.first,
                  window.windowID > 0,
                  window.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier
            else {
                finish(.failure(RecorderContentPickerError.failed("invalid-window-selection")))
                return
            }
            let application = window.owningApplication?.applicationName ?? ""
            let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let summary = [application, title].filter { !$0.isEmpty }.joined(separator: " — ")
            finish(.success(RecorderContentSelection(
                filter: filter,
                summary: summary.isEmpty
                    ? L10n.string("recorder.source.selection", "Ausgewählte Quelle")
                    : summary,
                windowID: window.windowID,
                displayID: nil
            )))
        case .display:
            guard filter.includedDisplays.count == 1,
                  let display = filter.includedDisplays.first,
                  display.displayID > 0
            else {
                finish(.failure(RecorderContentPickerError.failed("invalid-display-selection")))
                return
            }
            finish(.success(RecorderContentSelection(
                filter: filter,
                summary: L10n.format("recorder.source.display.summary", "Display %u", display.displayID),
                windowID: nil,
                displayID: display.displayID
            )))
        case .region:
            finish(.failure(RecorderContentPickerError.failed("invalid-picker-mode")))
        }
    }

    func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        guard !isNativeFallbackPresented else { return }
        guard let activeMode else {
            finish(.failure(RecorderContentPickerError.failed(String(describing: type(of: error)))))
            return
        }
        fallbackTask?.cancel()
        isNativeFallbackPresented = true
        picker.isActive = false
        fallbackTask = Task { @MainActor [weak self] in
            await self?.presentNativeFallback(mode: activeMode)
        }
    }

    private func finish(_ result: Result<RecorderContentSelection, Error>) {
        guard let continuation else { return }
        fallbackTask?.cancel()
        fallbackTask = nil
        self.continuation = nil
        activeMode = nil
        isNativeFallbackPresented = false
        continuation.resume(with: result)
    }

    private func presentNativeFallback(mode: RecorderSourceMode) async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
            guard continuation != nil else { return }
            switch mode {
            case .window:
                let windows = content.windows
                    .filter { window in
                        window.windowID > 0
                            && window.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier
                            && window.frame.width >= 80
                            && window.frame.height >= 60
                    }
                    .sorted { fallbackWindowTitle($0) < fallbackWindowTitle($1) }
                let choices = Self.disambiguatedFallbackChoices(windows.map {
                    RecorderNativeFallbackChoice(
                        contentID: $0.windowID,
                        title: fallbackWindowTitle($0)
                    )
                })
                guard let selectedWindowID = fallbackChoice(
                    title: L10n.string("recorder.picker.fallback.window.title", "Fenster auswählen"),
                    detail: L10n.string(
                        "recorder.picker.fallback.detail",
                        "Die macOS-Auswahl wurde nicht angezeigt. Wähle die Quelle aus der lokalen ScreenCaptureKit-Liste."
                    ),
                    choices: choices
                ) else {
                    finish(.failure(RecorderContentPickerError.cancelled))
                    return
                }
                let refreshedContent = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                guard let window = refreshedContent.windows.first(where: {
                    $0.windowID == selectedWindowID
                        && $0.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier
                        && $0.frame.width >= 80
                        && $0.frame.height >= 60
                }) else {
                    finish(.failure(RecorderContentPickerError.failed("selected-window-unavailable")))
                    return
                }
                let selectedTitle = choices.first(where: { $0.contentID == selectedWindowID })?.title
                    ?? fallbackWindowTitle(window)
                finish(.success(RecorderContentSelection(
                    filter: SCContentFilter(desktopIndependentWindow: window),
                    summary: selectedTitle,
                    windowID: window.windowID,
                    displayID: nil
                )))
            case .display:
                let displays = content.displays.sorted { $0.displayID < $1.displayID }
                let choices = displays.map {
                    RecorderNativeFallbackChoice(
                        contentID: $0.displayID,
                        title: L10n.format(
                            "recorder.picker.fallback.display.choice",
                            "Display %u — %d × %d",
                            $0.displayID,
                            $0.width,
                            $0.height
                        )
                    )
                }
                guard let selectedDisplayID = fallbackChoice(
                    title: L10n.string("recorder.picker.fallback.display.title", "Display auswählen"),
                    detail: L10n.string(
                        "recorder.picker.fallback.detail",
                        "Die macOS-Auswahl wurde nicht angezeigt. Wähle die Quelle aus der lokalen ScreenCaptureKit-Liste."
                    ),
                    choices: choices
                ), let display = displays.first(where: { $0.displayID == selectedDisplayID }) else {
                    finish(.failure(RecorderContentPickerError.cancelled))
                    return
                }
                let ownApplications = content.applications.filter {
                    $0.bundleIdentifier == Bundle.main.bundleIdentifier
                }
                finish(.success(RecorderContentSelection(
                    filter: SCContentFilter(
                        display: display,
                        excludingApplications: ownApplications,
                        exceptingWindows: []
                    ),
                    summary: choices.first(where: { $0.contentID == selectedDisplayID })?.title
                        ?? L10n.format("recorder.source.display.summary", "Display %u", display.displayID),
                    windowID: nil,
                    displayID: display.displayID
                )))
            case .region:
                finish(.failure(RecorderContentPickerError.failed("invalid-picker-mode")))
            }
        } catch {
            finish(.failure(RecorderContentPickerError.failed(String(describing: type(of: error)))))
        }
    }

}
