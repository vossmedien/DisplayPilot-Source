import AppKit
import Foundation

struct DisplayPilotCommandApplicationContext: Equatable, Sendable {
    var processIdentifier: Int32
    var bundleIdentifier: String
    var name: String

    init?(_ application: NSRunningApplication?) {
        guard let application,
              let bundleIdentifier = application.bundleIdentifier,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        processIdentifier = application.processIdentifier
        self.bundleIdentifier = bundleIdentifier
        name = application.localizedName ?? bundleIdentifier
    }
}

struct DisplayPilotCommandSearchContext: Equatable, Sendable {
    var query: String
    var targetApplication: DisplayPilotCommandApplicationContext?
}

@MainActor
protocol DisplayPilotCommandProviding: AnyObject {
    var id: String { get }
    func immediateCommands(for context: DisplayPilotCommandSearchContext) -> [DisplayPilotCommand]?
    func commands(for context: DisplayPilotCommandSearchContext) async -> [DisplayPilotCommand]
    func cancel()
}

extension DisplayPilotCommandProviding {
    func immediateCommands(for context: DisplayPilotCommandSearchContext) -> [DisplayPilotCommand]? { nil }
    func cancel() {}
}

@MainActor
final class DisplayPilotCoreCommandProvider: DisplayPilotCommandProviding {
    let id = "displaypilot"
    private let runtime: DisplayPilotActionRuntime

    init(runtime: DisplayPilotActionRuntime = .shared) {
        self.runtime = runtime
    }

    func immediateCommands(for context: DisplayPilotCommandSearchContext) -> [DisplayPilotCommand]? {
        DisplayPilotCommandCatalog.commands(runtime: runtime)
    }

    func commands(for context: DisplayPilotCommandSearchContext) async -> [DisplayPilotCommand] {
        immediateCommands(for: context) ?? []
    }
}
