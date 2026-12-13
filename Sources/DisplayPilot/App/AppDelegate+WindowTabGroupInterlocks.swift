import Combine
import Foundation

extension AppDelegate {
    func observeWindowTabGroupInterlocks() {
        let recorder = container.extensionPlatformStore.screenRecorderController.store
        recorder.$sessionState
            .map(\.isCapturing)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureWindowTabGroups()
                }
            }
            .store(in: &cancellables)

        let export = recorder.exportStore
        Publishers.CombineLatest3(export.$phase, export.$isChoosingDestination, export.$isExportTaskActive)
            .map { phase, isChoosingDestination, isExportTaskActive in
                phase.isRunning || isChoosingDestination || isExportTaskActive
            }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureWindowTabGroups()
                }
            }
            .store(in: &cancellables)
    }
}
