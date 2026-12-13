import CoreGraphics
import Foundation

struct DisplayInputDevice: Identifiable, Hashable, Sendable {
    let id: String
    let display: DisplayIdentity
    let backend: InputSwitchBackend
    let sources: [DisplayInputSource]
    let runtimeDisplayID: CGDirectDisplayID?

    init(
        id: String,
        display: DisplayIdentity,
        backend: InputSwitchBackend,
        sources: [DisplayInputSource],
        runtimeDisplayID: CGDirectDisplayID? = nil
    ) {
        self.id = id
        self.display = display
        self.backend = backend
        self.sources = sources
        self.runtimeDisplayID = runtimeDisplayID
    }

    func source(withID sourceID: String) -> DisplayInputSource? {
        sources.first { $0.id == sourceID }
    }

    func source(withRawValue value: String) -> DisplayInputSource? {
        sources.first { $0.value.caseInsensitiveCompare(value) == .orderedSame }
    }

    func connected(to display: DimmableDisplay) -> DisplayInputDevice {
        DisplayInputDevice(
            id: id,
            display: self.display.renamed(to: display.name),
            backend: backend,
            sources: sources,
            runtimeDisplayID: display.id
        )
    }
}

struct DisplayInputSource: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let value: String
    let systemImage: String
}

enum InputSwitchBackend: String, Hashable, Sendable {
    case webOS
    case ddcCI

    var title: String {
        switch self {
        case .webOS:
            "webOS"
        case .ddcCI:
            "DDC/CI"
        }
    }
}
