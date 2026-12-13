import AppKit
import Foundation

extension AppDelegate {
    func startPasteMCPQAProcess() {
        NSApp.setActivationPolicy(.prohibited)
        Task.detached(priority: .utility) {
            let report = await PasteMCPReadinessQAService().run()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard let data = try? encoder.encode(report) else {
                exit(EXIT_FAILURE)
            }
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
            exit(report.status == .ready ? EXIT_SUCCESS : 2)
        }
    }
}
