import Foundation

enum ProjectAssetRecipe: Codable, Equatable, Sendable {
    case originalCopy
    case webImage(ProjectAssetWebImageOptions)
    case projectShare
}

struct ProjectAssetWebImageOptions: Codable, Equatable, Sendable {
    static let projectShare = ProjectAssetWebImageOptions(maximumPixelDimension: 4_096, jpegQuality: 0.94)
    var maximumPixelDimension: Int
    var format: ProjectAssetWebImageFormat
    var stripMetadata: Bool
    var jpegQuality: Double

    init(
        maximumPixelDimension: Int = 2_048,
        format: ProjectAssetWebImageFormat = .automatic,
        stripMetadata: Bool = true,
        jpegQuality: Double = 0.84
    ) {
        self.maximumPixelDimension = maximumPixelDimension
        self.format = format
        self.stripMetadata = stripMetadata
        self.jpegQuality = jpegQuality
    }
}

enum ProjectAssetWebImageFormat: String, Codable, CaseIterable, Sendable {
    case automatic
    case png
    case jpeg
}

struct ProjectAssetRequest: Sendable {
    var sourceURL: URL
    var destinationDirectory: URL
    var requestedName: String
    var recipe: ProjectAssetRecipe

    init(sourceURL: URL, destinationDirectory: URL, requestedName: String, recipe: ProjectAssetRecipe) {
        self.sourceURL = sourceURL
        self.destinationDirectory = destinationDirectory
        self.requestedName = requestedName
        self.recipe = recipe
    }
}

struct ProjectAssetPreview: Equatable, Sendable {
    var sourceURL: URL
    var sourceByteCount: Int64
    var sourceKind: ProjectAssetSourceKind
    var recipe: ProjectAssetRecipe
    var targetURL: URL
    var destinationState: ProjectAssetDestinationState
    var imagePixelSize: ProjectAssetPixelSize?
    var outputFormat: ProjectAssetOutputFormat
}

enum ProjectAssetSourceKind: String, Equatable, Sendable {
    case file
    case image
}

enum ProjectAssetOutputFormat: String, Equatable, Sendable {
    case original
    case png
    case jpeg
}

struct ProjectAssetPixelSize: Codable, Equatable, Sendable {
    var width: Int
    var height: Int
}

enum ProjectAssetDestinationState: Equatable, Sendable {
    case available
    case nameConflict
    case inaccessible
}

struct ProjectAssetReceipt: Codable, Equatable, Sendable {
    var version: Int
    var id: String
    var outputURL: URL
    var byteCount: Int64
    var sha256: String
    var inode: UInt64?

    init(
        version: Int = 1,
        id: String = UUID().uuidString,
        outputURL: URL,
        byteCount: Int64,
        sha256: String,
        inode: UInt64?
    ) {
        self.version = version
        self.id = id
        self.outputURL = outputURL
        self.byteCount = byteCount
        self.sha256 = sha256
        self.inode = inode
    }
}

struct ProjectAssetLimits: Sendable {
    static let `default` = ProjectAssetLimits(
        maximumOriginalBytes: 256 * 1_024 * 1_024,
        maximumWebInputBytes: 80 * 1_024 * 1_024,
        maximumWebPixels: 60_000_000,
        maximumWebOutputBytes: 80 * 1_024 * 1_024
    )

    var maximumOriginalBytes: Int64
    var maximumWebInputBytes: Int64
    var maximumWebPixels: Int
    var maximumWebOutputBytes: Int
}

enum ProjectAssetError: Error, Equatable, Sendable {
    case cancelled
    case sourceUnavailable
    case sourceIsSymlink
    case destinationUnavailable
    case destinationIsSymlink
    case invalidName
    case nameConflict(URL)
    case inputTooLarge
    case imageRequired
    case unsupportedImage
    case imageTooLarge
    case jpegCannotRepresentTransparency
    case encodingFailed
    case undoUnavailable
    case undoRefusedBecauseChanged
}
