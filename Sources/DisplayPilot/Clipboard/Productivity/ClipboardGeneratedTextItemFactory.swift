import Foundation

struct ClipboardGeneratedTextItemFactory: Sendable {
    func make(text: String, title: String, localDevice: LocalDeviceIdentity) -> ClipboardItem {
        let now = Date()
        return ClipboardItem(
            kind: .text,
            representations: [ClipboardRepresentation(
                typeIdentifier: "public.utf8-plain-text",
                kind: .plainText,
                data: Data(text.utf8)
            )],
            source: ClipboardSource(
                bundleIdentifier: Bundle.main.bundleIdentifier,
                applicationName: "DisplayPilot",
                deviceIdentifier: localDevice.identifier,
                deviceName: localDevice.name,
                workspaceIdentifier: nil,
                projectIdentifier: nil,
                confidence: .exact
            ),
            occurredAt: now,
            observedAt: now,
            sequence: 0,
            title: String(title.prefix(160)),
            classifications: [.text]
        )
    }
}
