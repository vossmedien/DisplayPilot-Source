import CoreGraphics
import Foundation

struct ClipboardCaptureContext: Equatable, Sendable {
    var displayIdentifier: String?
    var displayName: String?
    var workspaceIdentifier: String?
    var workspaceName: String?
    var projectIdentifier: String?
    var projectName: String?
    var webURL: String? = nil

    static let empty = ClipboardCaptureContext()
}

struct ClipboardWindowContextSnapshot: Equatable, Sendable {
    var frame: CGRect?
    var title: String?
}

struct ClipboardProjectContext: Equatable, Sendable {
    var identifier: String
    var name: String
}

struct ClipboardAutomationMetadata: Equatable, Sendable {
    var kind: ClipboardItemKind
    var sourceBundleIdentifier: String?
    var displayIdentifier: String?
    var workspaceIdentifier: String?
    var projectIdentifier: String?
}
