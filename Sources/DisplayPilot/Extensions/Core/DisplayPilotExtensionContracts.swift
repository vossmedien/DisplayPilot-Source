import CoreGraphics
import Foundation

protocol ExtensionDataStoring: Sendable {
    func prepare() async throws
    func data(forKey key: String, extensionID: DisplayPilotExtensionID) async throws -> Data?
    func setData(_ data: Data, forKey key: String, extensionID: DisplayPilotExtensionID) async throws
    func keys(extensionID: DisplayPilotExtensionID) async throws -> [String]
    func removeData(forKey key: String, extensionID: DisplayPilotExtensionID) async throws
    func reset(extensionID: DisplayPilotExtensionID) async throws
    func close() async
}

protocol ExtensionPermissionResolving: Sendable {
    func missingPermissions(_ permissions: Set<PermissionKind>) async -> Set<PermissionKind>
}

protocol ExtensionClipboardIngesting: Sendable {
    func ingest(_ artifact: DisplayPilotExtensionArtifact, policy: ExtensionClipboardPolicy) async throws -> ExtensionClipboardResult
    func saveSnippet(
        _ artifact: ExtensionTextArtifact,
        name: String,
        collectionIDs: Set<String>
    ) async throws -> String
    func availableCollections() async throws -> [ClipboardCollection]
    func ensureDefaultCollection() async throws -> ClipboardCollection
}

extension ExtensionClipboardIngesting {
    func saveSnippet(
        _ artifact: ExtensionTextArtifact,
        name: String,
        collectionIDs: Set<String>
    ) async throws -> String {
        throw DisplayPilotExtensionError.capabilityDenied(.clipboardHistoryWrite)
    }

    func availableCollections() async throws -> [ClipboardCollection] { [] }

    func ensureDefaultCollection() async throws -> ClipboardCollection {
        throw DisplayPilotExtensionError.capabilityDenied(.clipboardHistoryWrite)
    }
}

protocol ExtensionOverlayPresenting: Sendable {
    func requestPresentation(extensionID: DisplayPilotExtensionID) async -> Bool
    func didDismiss(extensionID: DisplayPilotExtensionID) async
}

protocol ExtensionScreenCapturing: Sendable {
    func capture(rect: CGRect, displayID: CGDirectDisplayID) async throws -> CGImage
}

protocol ExtensionColorScreenCapturing: ExtensionScreenCapturing {
    func captureColor(rect: CGRect, displayID: CGDirectDisplayID) async throws -> CGImage
}

protocol ExtensionLiveScreenCapturing: ExtensionScreenCapturing {
    func beginLiveCapture(displayID: CGDirectDisplayID) async throws
    func captureLatest(rect: CGRect, displayID: CGDirectDisplayID) async throws -> CGImage
    func endLiveCapture() async
}

@MainActor
protocol ExtensionCommandRunning: AnyObject {
    func executeAndWait(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID,
        source: ExtensionCommandSource,
        payload: [String: ExtensionValue]
    ) async throws -> DisplayPilotExtensionCommandResult

    func execute(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID,
        source: ExtensionCommandSource
    )
}

struct DisplayPilotExtensionContext: Sendable {
    let extensionID: DisplayPilotExtensionID
    let capabilities: Set<DisplayPilotExtensionCapability>
    let dataStore: any ExtensionDataStoring
    let permissionResolver: any ExtensionPermissionResolving
    let clipboard: any ExtensionClipboardIngesting
    let overlayPresenter: any ExtensionOverlayPresenting
    let screenCapture: any ExtensionScreenCapturing
    let configuration: @Sendable () async -> [String: ExtensionValue]

    func require(_ capability: DisplayPilotExtensionCapability) throws {
        guard capabilities.contains(capability) else {
            throw DisplayPilotExtensionError.capabilityDenied(capability)
        }
    }
}

protocol DisplayPilotExtension: Sendable {
    nonisolated var descriptor: DisplayPilotExtensionDescriptor { get }
    func start(context: DisplayPilotExtensionContext) async throws
    func stop() async
    func execute(
        _ command: DisplayPilotExtensionCommand,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult
    func resetData(context: DisplayPilotExtensionContext) async throws
}

extension DisplayPilotExtension {
    func resetData(context: DisplayPilotExtensionContext) async throws {
        try await context.dataStore.reset(extensionID: descriptor.id)
    }
}

enum DisplayPilotExtensionArtifact: Equatable, Sendable {
    case text(ExtensionTextArtifact)
    case color(ExtensionColorArtifact)
    case image(ExtensionImageArtifact)
    case barcode(ExtensionBarcodeArtifact)
}

struct ExtensionTextArtifact: Equatable, Sendable {
    var text: String
    var title: String?
    var classifications: Set<ClipboardClassification>
    var sourceDisplayID: String?
}

struct ExtensionColorArtifact: Equatable, Sendable {
    var formattedValue: String
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double
    var colorSpaceName: String
    var sourceDisplayID: String?
}

struct ExtensionImageArtifact: Equatable, Sendable {
    static let maximumPNGBytes = 64 * 1_024 * 1_024
    static let maximumDimension = 65_535
    static let maximumPixelCount = 268_435_456

    var pngData: Data
    var pixelWidth: Int
    var pixelHeight: Int
    var sourceDisplayID: String?
    var title: String?
}

struct ExtensionBarcodeArtifact: Equatable, Sendable {
    var payload: String
    var symbology: String
    var sourceDisplayID: String?
}

enum ExtensionClipboardPolicy: Equatable, Sendable {
    case copyOnly
    case copyAndStore(collectionIDs: Set<String>, isPinned: Bool)
}

struct ExtensionClipboardResult: Equatable, Sendable {
    var didCopy: Bool
    var storedItemID: String?
    var wasSensitive: Bool
    var protectedVaultItemID: String?

    init(
        didCopy: Bool,
        storedItemID: String?,
        wasSensitive: Bool,
        protectedVaultItemID: String? = nil
    ) {
        self.didCopy = didCopy
        self.storedItemID = storedItemID
        self.wasSensitive = wasSensitive
        self.protectedVaultItemID = protectedVaultItemID
    }
}

enum DisplayPilotExtensionError: LocalizedError, Equatable {
    case invalidDescriptor
    case duplicateRegistration(DisplayPilotExtensionID)
    case unavailable(DisplayPilotExtensionID)
    case inactive(DisplayPilotExtensionID)
    case unsupportedCommand(ExtensionCommandID)
    case invalidPayload
    case capabilityDenied(DisplayPilotExtensionCapability)
    case productAccessRequired
    case permissionMissing(Set<PermissionKind>)
    case storageLimitExceeded
    case invalidStorageKey
    case conflictingApplication(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidDescriptor:
            L10n.string("extension.error.invalidDescriptor", "Die Erweiterungsbeschreibung ist ungültig.")
        case .duplicateRegistration:
            L10n.string("extension.error.duplicateRegistration", "Die Erweiterung wurde bereits registriert.")
        case .unavailable:
            L10n.string("extension.error.unavailable", "Diese Erweiterung ist in dieser DisplayPilot-Version nicht verfügbar.")
        case .inactive:
            L10n.string("extension.error.inactive", "Die Erweiterung ist nicht aktiv.")
        case .unsupportedCommand:
            L10n.string("extension.error.unsupportedCommand", "Die Erweiterung unterstützt diesen Befehl nicht.")
        case .invalidPayload:
            L10n.string("extension.error.invalidPayload", "Die Erweiterungsdaten sind ungültig oder zu groß.")
        case .capabilityDenied:
            L10n.string("extension.error.capabilityDenied", "Die Erweiterung darf diese Funktion nicht verwenden.")
        case .productAccessRequired:
            L10n.string(
                "extension.error.productAccessRequired",
                "Für diese Erweiterungsaktion ist ein aktiver Trial oder eine Lizenz erforderlich."
            )
        case .permissionMissing:
            L10n.string("extension.error.permissionMissing", "Eine erforderliche macOS-Berechtigung fehlt.")
        case .storageLimitExceeded:
            L10n.string("extension.error.storageLimitExceeded", "Der Erweiterungsdatensatz ist zu groß.")
        case .invalidStorageKey:
            L10n.string("extension.error.invalidStorageKey", "Der Erweiterungs-Schlüssel ist ungültig.")
        case .conflictingApplication:
            L10n.string(
                "extension.error.conflictingApplication",
                "Eine andere App verwendet bereits dieselben Tastenkürzel."
            )
        case .cancelled:
            L10n.string("extension.error.cancelled", "Der Erweiterungsvorgang wurde abgebrochen.")
        }
    }
}
