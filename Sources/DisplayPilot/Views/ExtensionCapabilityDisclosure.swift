import Foundation

enum ExtensionCapabilityDisclosure {
    static func text(for descriptor: DisplayPilotExtensionDescriptor) -> String {
        if descriptor.id == .finderCutPaste {
            return L10n.string(
                "extension.finderCutPaste.enableDisclosure",
                "DisplayPilot liest und filtert ⌘X und ⌘V ausschließlich im Finder. Die Dateioperation führt Finder aus. Benötigt: Bedienungshilfen, Eingabeüberwachung. Kein Netzwerkzugriff."
            )
        }
        if descriptor.id == .screenRecorder {
            return L10n.string(
                "extension.screenRecorder.enableDisclosure",
                "DisplayPilot zeichnet ausschließlich bewusst gewählte Fenster, Displays oder Bereiche lokal auf. Bildschirmaufnahme ist nur für neue Aufnahmen erforderlich; Bibliothek und Export bleiben ohne diese Freigabe verfügbar. Mikrofon, Kamera, Eingabeüberwachung und Cloud-Anbieter bleiben optional und werden erst nach bewusster Aktivierung verwendet. API-Schlüssel liegen nur im macOS-Schlüsselbund; Projekte werden nicht automatisch hochgeladen."
            )
        }
        if descriptor.id == .screenshotClipper {
            return L10n.string(
                "extension.screenshotClipper.enableDisclosure",
                "DisplayPilot erfasst ausschließlich den bewusst gewählten Bereich, das Fenster oder Display. Vor Kopieren und Speichern erscheint eine lokale Vorschau; Schwärzungen werden dauerhaft in Pixel abgeflacht. Bildschirmaufnahme ist für jede Aufnahme erforderlich, Bedienungshilfen nur für geführtes Scrolling. Die optionale Übernahme von ⇧⌘3, ⇧⌘4 und ⇧⌘5 benötigt zusätzlich Bedienungshilfen und Eingabeüberwachung und wird separat aktiviert. Es gibt keinen Netzwerkzugriff."
            )
        }
        let permissions = descriptor.requiredPermissions.map(\.title).sorted().joined(separator: ", ")
        return L10n.format(
            "extension.enable.detail",
            "DisplayPilot verarbeitet ausgewählte Bildschirminhalte lokal und darf in die Zwischenablage schreiben. Gespeicherte Daten werden separat verschlüsselt. Benötigt: %@. Kein Netzwerkzugriff.",
            permissions
        )
    }
}
