import AppKit
import Foundation

enum WorkspaceApplicationError: LocalizedError, Equatable {
    case invalidTarget
    case applicationMissing
    case applicationNotRunning
    case accessibilityRequired
    case documentStateUnavailable
    case unsavedDocuments
    case operationRejected

    var errorDescription: String? {
        switch self {
        case .invalidTarget: "Das Ziel ist ungültig."
        case .applicationMissing: "Die App ist nicht installiert."
        case .applicationNotRunning: "Die App läuft nicht."
        case .accessibilityRequired: "Sicheres Beenden benötigt Bedienungshilfen-Zugriff."
        case .documentStateUnavailable: "Ungespeicherte Dokumente können nicht zuverlässig ausgeschlossen werden."
        case .unsavedDocuments: "Die App hat ungespeicherte Dokumente und wurde nicht beendet."
        case .operationRejected: "macOS hat die Aktion nicht bestätigt."
        }
    }
}

enum WorkspaceQuitSafetyPolicy {
    static func inspection(editedStates: [Bool?]) -> WorkspaceDocumentSafetyInspection {
        if editedStates.contains(where: { $0 == true }) { return .unsaved }
        if editedStates.contains(where: { $0 == nil }) { return .unavailable }
        return .saved
    }

    static func validate(editedStates: [Bool?]) throws {
        try validate(inspection: inspection(editedStates: editedStates))
    }

    static func validate(inspection: WorkspaceDocumentSafetyInspection) throws {
        if inspection == .unsaved {
            throw WorkspaceApplicationError.unsavedDocuments
        }
        if inspection == .unavailable {
            throw WorkspaceApplicationError.documentStateUnavailable
        }
    }
}

@MainActor
protocol WorkspaceApplicationControlling {
    func preflight(_ item: WorkspaceLaunchItem) throws
    func preflight(_ action: WorkspaceApplicationAction) async throws
    func open(_ item: WorkspaceLaunchItem) async throws -> String?
    func hide(bundleIdentifier: String) throws
    func unhide(bundleIdentifier: String) throws
    func safelyQuit(bundleIdentifier: String) async throws
    func relaunch(bundleIdentifier: String) async throws
    func runningBundleIdentifiers() -> Set<String>
    func hiddenBundleIdentifiers() -> Set<String>
    func state(bundleIdentifier: String) -> WorkspaceApplicationRuntimeState
}

enum WorkspaceApplicationRuntimeState: Equatable, Sendable {
    case notRunning
    case running(isHidden: Bool)
}

@MainActor
final class WorkspaceApplicationService: WorkspaceApplicationControlling {
    private let workspace: NSWorkspace
    private let fileManager: FileManager
    private let documentSafetyGate: WorkspaceDocumentSafetyGate

    init(
        workspace: NSWorkspace = .shared,
        fileManager: FileManager = .default,
        documentInspector: any WorkspaceApplicationDocumentInspecting = WorkspaceAXDocumentInspector(),
        documentInspectionTimeout: TimeInterval = 1
    ) {
        self.workspace = workspace
        self.fileManager = fileManager
        self.documentSafetyGate = WorkspaceDocumentSafetyGate(
            inspector: documentInspector,
            timeout: documentInspectionTimeout
        )
    }

    func preflight(_ item: WorkspaceLaunchItem) throws {
        guard item.isSafeSceneTarget else { throw WorkspaceApplicationError.operationRejected }
        switch item.kind {
        case .application:
            guard workspace.urlForApplication(withBundleIdentifier: item.target) != nil else {
                throw WorkspaceApplicationError.applicationMissing
            }
        case .file, .folder:
            let path = NSString(string: item.target).expandingTildeInPath
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory),
                  (item.kind == .folder) == isDirectory.boolValue else {
                throw WorkspaceApplicationError.invalidTarget
            }
            if item.kind == .folder {
                let resolvedURL = URL(fileURLWithPath: path).resolvingSymlinksInPath()
                guard let values = try? resolvedURL.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                      values.isDirectory == true else {
                    throw WorkspaceApplicationError.invalidTarget
                }
                guard values.isPackage == false else {
                    throw WorkspaceApplicationError.operationRejected
                }
            }
            if item.kind == .file, fileManager.isExecutableFile(atPath: path) {
                throw WorkspaceApplicationError.operationRejected
            }
            if let identifier = item.preferredApplicationBundleIdentifier,
               workspace.urlForApplication(withBundleIdentifier: identifier) == nil {
                throw WorkspaceApplicationError.applicationMissing
            }
        case .url:
            guard URL(string: item.target)?.scheme != nil else {
                throw WorkspaceApplicationError.invalidTarget
            }
        }
    }

    func preflight(_ action: WorkspaceApplicationAction) async throws {
        guard let application = runningApplication(action.bundleIdentifier) else {
            throw WorkspaceApplicationError.applicationNotRunning
        }
        if action.kind == .safelyQuit {
            guard action.bundleIdentifier != Bundle.main.bundleIdentifier else {
                throw WorkspaceApplicationError.operationRejected
            }
            try await ensureDocumentsAreSaved(application)
        }
    }

    func open(_ item: WorkspaceLaunchItem) async throws -> String? {
        try preflight(item)
        switch item.kind {
        case .application:
            guard let url = workspace.urlForApplication(withBundleIdentifier: item.target) else {
                throw WorkspaceApplicationError.applicationMissing
            }
            let wasRunning = runningApplication(item.target) != nil
            _ = try await workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return wasRunning ? nil : item.target
        case .file, .folder:
            let path = NSString(string: item.target).expandingTildeInPath
            guard fileManager.fileExists(atPath: path) else {
                throw WorkspaceApplicationError.invalidTarget
            }
            let targetURL = URL(fileURLWithPath: path)
            if item.kind == .file, let identifier = item.preferredApplicationBundleIdentifier {
                guard let applicationURL = workspace.urlForApplication(withBundleIdentifier: identifier) else {
                    throw WorkspaceApplicationError.applicationMissing
                }
                let wasRunning = runningApplication(identifier) != nil
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                _ = try await workspace.open([targetURL], withApplicationAt: applicationURL, configuration: configuration)
                return wasRunning ? nil : identifier
            }
            guard workspace.open(targetURL) else { throw WorkspaceApplicationError.invalidTarget }
            return nil
        case .url:
            guard let url = URL(string: item.target), url.scheme != nil, workspace.open(url) else {
                throw WorkspaceApplicationError.invalidTarget
            }
            return nil
        }
    }

    func hide(bundleIdentifier: String) throws {
        guard let application = runningApplication(bundleIdentifier) else {
            throw WorkspaceApplicationError.applicationNotRunning
        }
        guard application.hide() else { throw WorkspaceApplicationError.operationRejected }
    }

    func unhide(bundleIdentifier: String) throws {
        guard let application = runningApplication(bundleIdentifier) else {
            throw WorkspaceApplicationError.applicationNotRunning
        }
        guard application.unhide() else { throw WorkspaceApplicationError.operationRejected }
    }

    func safelyQuit(bundleIdentifier: String) async throws {
        guard bundleIdentifier != Bundle.main.bundleIdentifier,
              let application = runningApplication(bundleIdentifier) else {
            throw WorkspaceApplicationError.applicationNotRunning
        }
        let processIdentifier = application.processIdentifier
        try await ensureDocumentsAreSaved(application)
        guard let confirmedApplication = runningApplication(bundleIdentifier),
              confirmedApplication.processIdentifier == processIdentifier,
              confirmedApplication.terminate() else {
            throw WorkspaceApplicationError.operationRejected
        }
    }

    func relaunch(bundleIdentifier: String) async throws {
        guard let url = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            throw WorkspaceApplicationError.applicationMissing
        }
        _ = try await workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func runningBundleIdentifiers() -> Set<String> {
        Set(workspace.runningApplications.compactMap(\.bundleIdentifier))
    }

    func hiddenBundleIdentifiers() -> Set<String> {
        Set(workspace.runningApplications.filter(\.isHidden).compactMap(\.bundleIdentifier))
    }

    func state(bundleIdentifier: String) -> WorkspaceApplicationRuntimeState {
        guard let application = runningApplication(bundleIdentifier) else { return .notRunning }
        return .running(isHidden: application.isHidden)
    }

    private func runningApplication(_ bundleIdentifier: String) -> NSRunningApplication? {
        workspace.runningApplications.first { $0.bundleIdentifier == bundleIdentifier }
    }

    private func ensureDocumentsAreSaved(_ application: NSRunningApplication) async throws {
        let inspection = await documentSafetyGate.inspect(
            processIdentifier: application.processIdentifier
        )
        try WorkspaceQuitSafetyPolicy.validate(inspection: inspection)
    }
}
