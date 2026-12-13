import Foundation

enum ClipboardCutConfirmationMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off
    case visual
    case visualAndSound

    var id: String { rawValue }
    var showsFeedback: Bool { self != .off }
    var playsSound: Bool { self == .visualAndSound }

    var title: String {
        switch self {
        case .off:
            L10n.string("clipboard.cutFeedback.mode.off", "Aus")
        case .visual:
            L10n.string("clipboard.cutFeedback.mode.visual", "Visuell")
        case .visualAndSound:
            L10n.string("clipboard.cutFeedback.mode.sound", "Visuell und Ton")
        }
    }
}

struct ClipboardCutConfirmationRequest: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case clipboard
        case finderArmed
        case vaultStored
        case vaultFull
    }

    let kind: Kind
    let processIdentifier: Int32
    let sourceBundleIdentifier: String?
    let sourceDisplayIdentifier: String?
    let pasteboardTypes: Set<String>
    let occurredAt: Date

    static func finderArmed(processIdentifier: Int32) -> Self {
        Self(
            kind: .finderArmed,
            processIdentifier: processIdentifier,
            sourceBundleIdentifier: "com.apple.finder",
            sourceDisplayIdentifier: nil,
            pasteboardTypes: [],
            occurredAt: Date()
        )
    }

    static func vaultFull(processIdentifier: Int32) -> Self {
        Self(
            kind: .vaultFull,
            processIdentifier: processIdentifier,
            sourceBundleIdentifier: nil,
            sourceDisplayIdentifier: nil,
            pasteboardTypes: [],
            occurredAt: Date()
        )
    }

    static func vaultStored(processIdentifier: Int32) -> Self {
        Self(
            kind: .vaultStored,
            processIdentifier: processIdentifier,
            sourceBundleIdentifier: nil,
            sourceDisplayIdentifier: nil,
            pasteboardTypes: [],
            occurredAt: Date()
        )
    }
}
