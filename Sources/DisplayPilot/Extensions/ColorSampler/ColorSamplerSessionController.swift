import AppKit
import Foundation

@MainActor
protocol ColorSamplerSessionControlling: AnyObject, Sendable {
    func pickColor(configuration: ColorSamplerConfiguration) async throws -> ScreenColorSample
    func cancel()
}

@MainActor
final class ColorSamplerSessionController: ColorSamplerSessionControlling {
    private struct PendingHover {
        let selection: ScreenSelectionResult
        let configuration: ColorSamplerConfiguration
    }

    private static let previewInterval: Duration = .milliseconds(33)

    private let selectionCoordinator: ScreenSelectionCoordinator
    private let samplingService: ScreenColorSamplingService
    private let conversionService: ColorConversionService
    private let hudController: ColorSamplerHUDPanelController
    private var hoverTask: Task<Void, Never>?
    private var pendingHover: PendingHover?

    init(
        selectionCoordinator: ScreenSelectionCoordinator,
        samplingService: ScreenColorSamplingService,
        conversionService: ColorConversionService = ColorConversionService(),
        hudController: ColorSamplerHUDPanelController = ColorSamplerHUDPanelController()
    ) {
        self.selectionCoordinator = selectionCoordinator
        self.samplingService = samplingService
        self.conversionService = conversionService
        self.hudController = hudController
    }

    func pickColor(configuration: ColorSamplerConfiguration) async throws -> ScreenColorSample {
        hoverTask?.cancel()
        let cursor = ScreenCoordinateMapper.coreGraphicsPoint(
            fromAppKit: NSEvent.mouseLocation,
            mainDisplayHeight: CGDisplayBounds(CGMainDisplayID()).height
        )
        hudController.model.prepare()
        do {
            let selection = try await selectionCoordinator.selectPoint(
                onHover: { [weak self] selection in
                    self?.scheduleHoverSample(selection, configuration: configuration)
                },
                onCommit: { [weak self] in
                    self?.clearHoverState()
                    self?.hudController.hide()
                },
                onPrepared: { [weak self] in
                    self?.hudController.show(near: cursor)
                }
            )
            clearHoverState()
            hudController.hide()
            await samplingService.endPreviewSession()
            return try await samplingService.sample(
                globalPoint: selection.globalPoint,
                displayID: selection.displayID
            )
        } catch {
            clearHoverState()
            hudController.hide()
            await samplingService.endPreviewSession()
            throw error
        }
    }

    func cancel() {
        clearHoverState()
        selectionCoordinator.cancel()
        hudController.hide()
        Task { [samplingService] in
            await samplingService.endPreviewSession()
        }
    }

    private func scheduleHoverSample(
        _ selection: ScreenSelectionResult,
        configuration: ColorSamplerConfiguration
    ) {
        pendingHover = PendingHover(
            selection: selection,
            configuration: configuration
        )
        guard hoverTask == nil else { return }
        hoverTask = Task { [weak self] in
            await self?.drainHoverSamples()
        }
    }

    private func drainHoverSamples() async {
        defer { hoverTask = nil }
        while !Task.isCancelled {
            do {
                guard !Task.isCancelled, let pending = pendingHover else { return }
                pendingHover = nil
                hudController.show(near: pending.selection.globalPoint)
                let sample = try await samplingService.samplePreview(
                    globalPoint: pending.selection.globalPoint,
                    displayID: pending.selection.displayID
                )
                guard !Task.isCancelled else { return }
                let formatted = conversionService.format(
                    sample.color,
                    as: pending.configuration.outputFormat,
                    options: pending.configuration.formatting
                )
                hudController.model.update(sample: sample, formattedValue: formatted)
                if pendingHover == nil { return }
                try await Task.sleep(for: Self.previewInterval)
            } catch is CancellationError {
                return
            } catch {
                DisplayPilotLog.app.debug("Color sampler hover preview unavailable")
                hudController.model.show(error: error)
                if pendingHover == nil { return }
                try? await Task.sleep(for: Self.previewInterval)
            }
        }
    }

    private func clearHoverState() {
        hoverTask?.cancel()
        hoverTask = nil
        pendingHover = nil
    }
}
