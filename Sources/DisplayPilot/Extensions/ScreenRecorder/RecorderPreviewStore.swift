@preconcurrency import AVFoundation
import Combine
import Foundation
import RecorderCore

enum RecorderPreviewProxyState: Equatable {
    case idle
    case preparing
    case ready
    case sourceFallback
}

@MainActor
final class RecorderPreviewStore: ObservableObject {
    @Published private(set) var player = AVPlayer()
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var currentTimeMs: Int64 = 0
    @Published private(set) var proxyState: RecorderPreviewProxyState = .idle
    @Published private(set) var proxyErrorMessage: String?
    @Published private(set) var waveforms: [String: RecorderWaveformEnvelope] = [:]
    @Published private(set) var isPreparingWaveforms = false
    @Published private(set) var waveformErrorMessage: String?

    private let exportService = RecorderAVExportService()
    private let derivativeService = RecorderProjectDerivativeService()
    private var editorObservation: AnyCancellable?
    private var loadTask: Task<Void, Never>?
    private var waveformTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var activeLoadID: UUID?
    private var isActive = false
    private var boundProject: (document: RecorderProjectDocument, bundleURL: URL)?

    init() {
        player.actionAtItemEnd = .pause
        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let seconds = CMTimeGetSeconds(self.player.currentTime())
                self.currentTimeMs = seconds.isFinite ? Int64((max(seconds, 0) * 1_000).rounded()) : 0
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    deinit {
        loadTask?.cancel()
        waveformTask?.cancel()
        monitorTask?.cancel()
    }

    func bind(to editor: RecorderProjectEditorStore) {
        editorObservation = editor.$document
            .combineLatest(editor.$selectedProjectURL)
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { @Sendable [weak self] document, url in
                Task { @MainActor [weak self] in
                    guard let document, let url else {
                        self?.present(nil)
                        return
                    }
                    self?.present((document, url))
                }
            }
    }

    func present(_ project: (document: RecorderProjectDocument, bundleURL: URL)?) {
        boundProject = project
        guard let project else {
            clear()
            return
        }
        if isActive { load(document: project.document, bundleURL: project.bundleURL) }
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            present(boundProject)
        } else {
            clear()
        }
    }

    func load(document: RecorderProjectDocument, bundleURL: URL) {
        loadTask?.cancel()
        waveformTask?.cancel()
        let loadID = UUID()
        activeLoadID = loadID
        isLoading = true
        errorMessage = nil
        proxyState = .idle
        proxyErrorMessage = nil
        waveforms = [:]
        isPreparingWaveforms = true
        waveformErrorMessage = nil

        waveformTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let generated = try await self.derivativeService.loadOrGenerateWaveforms(
                    document: document,
                    bundleURL: bundleURL
                )
                guard !Task.isCancelled, self.activeLoadID == loadID else { return }
                self.waveforms = generated
                self.isPreparingWaveforms = false
            } catch is CancellationError {
                guard self.activeLoadID == loadID else { return }
                self.isPreparingWaveforms = false
            } catch {
                guard self.activeLoadID == loadID else { return }
                self.isPreparingWaveforms = false
                self.waveformErrorMessage = PrivacyRedactor.redactSensitiveText(
                    error.localizedDescription
                )
            }
        }

        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if let cachedProxy = try? await self.derivativeService.cachedProxyURL(
                    document: document,
                    bundleURL: bundleURL
                ) {
                    guard !Task.isCancelled, self.activeLoadID == loadID else { return }
                    self.player.replaceCurrentItem(with: AVPlayerItem(url: cachedProxy))
                    self.proxyState = .ready
                    self.isLoading = false
                    return
                }
                let item = try await self.exportService.previewItem(
                    document: document,
                    bundleURL: bundleURL
                )
                guard !Task.isCancelled, self.activeLoadID == loadID else { return }
                self.player.replaceCurrentItem(with: item)
                self.isLoading = false
                self.proxyState = .preparing
                do {
                    let proxyURL = try await self.derivativeService.prepareProxy(
                        document: document,
                        bundleURL: bundleURL
                    )
                    guard !Task.isCancelled, self.activeLoadID == loadID else { return }
                    self.replaceCurrentItemWithProxy(at: proxyURL)
                    self.proxyState = .ready
                } catch is CancellationError {
                    return
                } catch {
                    guard self.activeLoadID == loadID else { return }
                    self.proxyState = .sourceFallback
                    self.proxyErrorMessage = PrivacyRedactor.redactSensitiveText(
                        error.localizedDescription
                    )
                }
            } catch is CancellationError {
                guard self.activeLoadID == loadID else { return }
                self.isLoading = false
            } catch {
                guard self.activeLoadID == loadID else { return }
                self.player.replaceCurrentItem(with: nil)
                self.isLoading = false
                self.errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

    func togglePlayback() {
        if player.timeControlStatus == .playing {
            player.pause()
        } else {
            player.play()
        }
    }

    func seek(to milliseconds: Int64) {
        let time = CMTime(value: max(milliseconds, 0), timescale: 1_000)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func clear() {
        loadTask?.cancel()
        waveformTask?.cancel()
        activeLoadID = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentTimeMs = 0
        isLoading = false
        errorMessage = nil
        proxyState = .idle
        proxyErrorMessage = nil
        waveforms = [:]
        isPreparingWaveforms = false
        waveformErrorMessage = nil
    }

    private func replaceCurrentItemWithProxy(at url: URL) {
        let currentTime = player.currentTime()
        let wasPlaying = player.timeControlStatus == .playing
        player.pause()
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        player.seek(to: currentTime, toleranceBefore: .zero, toleranceAfter: .zero)
        if wasPlaying { player.play() }
    }
}
