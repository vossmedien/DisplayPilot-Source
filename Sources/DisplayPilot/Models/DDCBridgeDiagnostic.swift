import Foundation

struct DDCBridgeDiagnostic: Identifiable, Sendable {
    let display: DisplayIdentity
    let vendorID: UInt32?
    let productID: UInt32?
    let serialNumber: UInt32?
    let statusCode: Int32?
    let busCount: UInt32

    var id: String { display.id }

    var isAvailable: Bool {
        statusCode == 0 && busCount > 0
    }

    var stateTitle: String {
        if isAvailable {
            return L10n.string("ddc.state.ready", "Bereit")
        }

        guard let statusCode else {
            return L10n.string("ddc.state.disconnected", "Nicht verbunden")
        }

        switch statusCode {
        case -1001:
            return L10n.string("ddc.state.noMatch", "Kein DDC-Match")
        case -1002:
            return L10n.string("ddc.state.noFramebuffer", "Framebuffer fehlt")
        case -1003:
            return L10n.string("ddc.state.noI2CBus", "Kein I2C-Bus")
        case -1004:
            return L10n.string("ddc.state.interfaceBlocked", "Interface blockiert")
        case -1005, -1006:
            return L10n.string("ddc.state.sendFailed", "Sendefehler")
        case -1007:
            return L10n.string("ddc.state.invalidIDs", "Ungültige IDs")
        case -1008:
            return L10n.string("ddc.state.avServiceMissing", "AV-Service fehlt")
        case -1009:
            return L10n.string("ddc.state.avSendFailed", "AV-Sendefehler")
        default:
            return L10n.format("ddc.state.status", "Status %d", statusCode)
        }
    }

    var detail: String {
        if isAvailable {
            return L10n.format(
                busCount == 1 ? "ddc.detail.ready.one" : "ddc.detail.ready.many",
                busCount == 1 ? "%d DDC/I2C-Bus gefunden." : "%d DDC/I2C-Busse gefunden.",
                busCount
            )
        }

        guard let statusCode else {
            return L10n.string(
                "ddc.detail.disconnected",
                "CoreGraphics meldet dieses Display aktuell nicht als verbunden."
            )
        }

        switch statusCode {
        case -1001:
            return "Die klassische IOFramebuffer/IODisplayConnect-Route findet dieses Display nicht. Auf Apple Silicon braucht das wahrscheinlich den DCP/IOAV-Backendpfad."
        case -1002:
            return "Das Display wurde erkannt, aber keinem nutzbaren Framebuffer zugeordnet."
        case -1003:
            return "Das Display wurde erkannt, aber macOS stellt keinen klassischen DDC/I2C-Bus bereit."
        case -1004:
            return L10n.string(
                "ddc.detail.interfaceBlocked",
                "Der DDC/I2C-Bus ist vorhanden, konnte aber nicht geöffnet werden."
            )
        case -1005:
            return "Die DDC-Nachricht konnte nicht gesendet werden."
        case -1006:
            return "Der DDC-Request wurde vom Interface abgelehnt."
        case -1007:
            return L10n.string(
                "ddc.detail.invalidIDs",
                "Vendor-, Product- oder Serial-ID ist unvollständig."
            )
        case -1008:
            return L10n.string(
                "ddc.detail.avServiceMissing",
                "Der Apple-Silicon-DCP/IOAV-Service wurde für dieses Display nicht gefunden."
            )
        case -1009:
            return "Der Apple-Silicon-DCP/IOAV-Service wurde gefunden, hat die DDC-Nachricht aber abgelehnt."
        default:
            return "Unbekannter DDC-Status \(statusCode)."
        }
    }

    var hardwareID: String {
        guard let vendorID, let productID, let serialNumber else {
            return "keine Hardware-ID"
        }

        return "v\(vendorID) p\(productID) s\(serialNumber)"
    }
}
