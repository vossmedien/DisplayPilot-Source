import Foundation

struct ProjectTemplateDefinition: Codable, Equatable, Identifiable, Sendable {
    static let currentVersion = 1

    var version: Int
    var id: String
    var title: String
    var summary: String
    var variables: [ProjectTemplateVariable]
    var directories: [String]
    var textFiles: [ProjectTemplateTextFile]

    init(
        version: Int = currentVersion,
        id: String = UUID().uuidString,
        title: String,
        summary: String,
        variables: [ProjectTemplateVariable] = [],
        directories: [String],
        textFiles: [ProjectTemplateTextFile]
    ) {
        self.version = version
        self.id = id
        self.title = title
        self.summary = summary
        self.variables = variables
        self.directories = directories
        self.textFiles = textFiles
    }
}

struct ProjectTemplateVariable: Codable, Equatable, Identifiable, Sendable {
    var key: String
    var title: String
    var isRequired: Bool

    var id: String { key }

    init(key: String, title: String, isRequired: Bool = true) {
        self.key = key
        self.title = title
        self.isRequired = isRequired
    }
}

struct ProjectTemplateTextFile: Codable, Equatable, Identifiable, Sendable {
    var path: String
    var contents: String
    var substitutesProjectValues: Bool

    var id: String { path }

    init(path: String, contents: String, substitutesProjectValues: Bool = true) {
        self.path = path
        self.contents = contents
        self.substitutesProjectValues = substitutesProjectValues
    }
}

struct ProjectTemplateValues: Codable, Equatable, Sendable {
    var projectName: String
    var values: [String: String]

    init(projectName: String, values: [String: String] = [:]) {
        self.projectName = projectName
        self.values = values
    }
}

struct ProjectTemplateRequest: Sendable {
    var template: ProjectTemplateDefinition
    var values: ProjectTemplateValues
    var destinationDirectory: URL

    init(template: ProjectTemplateDefinition, values: ProjectTemplateValues, destinationDirectory: URL) {
        self.template = template
        self.values = values
        self.destinationDirectory = destinationDirectory
    }
}

struct ProjectTemplatePreview: Equatable, Sendable {
    var projectName: String
    var destinationDirectory: URL
    var targetURL: URL
    var entries: [ProjectTemplatePreviewEntry]
    var destinationState: ProjectTemplateDestinationState
}

struct ProjectTemplatePreviewEntry: Equatable, Identifiable, Sendable {
    enum Kind: String, Equatable, Sendable { case directory, textFile }

    var relativePath: String
    var kind: Kind
    var textContents: String?

    var id: String { "\(kind.rawValue):\(relativePath)" }
}

enum ProjectTemplateDestinationState: Equatable, Sendable {
    case available
    case nameConflict
    case inaccessible
}

struct ProjectTemplateCreationReceipt: Codable, Equatable, Sendable {
    var version: Int
    var id: String
    var createdRootURL: URL
    var createdAt: Date
    var manifest: [ProjectTemplateManifestEntry]

    init(
        version: Int = 1,
        id: String = UUID().uuidString,
        createdRootURL: URL,
        createdAt: Date = Date(),
        manifest: [ProjectTemplateManifestEntry]
    ) {
        self.version = version
        self.id = id
        self.createdRootURL = createdRootURL
        self.createdAt = createdAt
        self.manifest = manifest
    }
}

struct ProjectTemplateManifestEntry: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Equatable, Sendable { case directory, textFile }

    var relativePath: String
    var kind: Kind
    var byteCount: Int
    var sha256: String?
    var inode: UInt64?
}

struct ProjectTemplateStructureImportPolicy: Codable, Equatable, Sendable {
    static let boundedDefault = ProjectTemplateStructureImportPolicy(
        maximumDepth: 6,
        maximumEntries: 80,
        maximumTextFileBytes: 128 * 1_024
    )

    var maximumDepth: Int
    var maximumEntries: Int
    var maximumTextFileBytes: Int
}

enum ProjectTemplateError: Error, Equatable, Sendable {
    case cancelled
    case invalidTemplate
    case unsupportedTemplateVersion(Int)
    case invalidProjectName
    case invalidVariable(String)
    case missingVariable(String)
    case destinationUnavailable
    case destinationIsSymlink
    case nameConflict(URL)
    case unsafePath(String)
    case symlinkDetected(String)
    case unsupportedImportedFile(String)
    case importLimitExceeded
    case undoUnavailable
    case undoRefusedBecauseChanged(String)
}
