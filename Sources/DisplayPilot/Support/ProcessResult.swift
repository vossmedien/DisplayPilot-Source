import Foundation

struct ProcessResult: Sendable {
    let status: Int32
    let output: String
    let error: String

    var succeeded: Bool {
        status == 0
    }
}

enum ProcessRunnerError: LocalizedError {
    case launchFailed(String)
    case nonZeroExit(ProcessResult)
    case timedOut
    case cancelled

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message):
            return L10n.format("process.error.launchFailed", "Prozess konnte nicht gestartet werden: %@.", message)
        case .nonZeroExit(let result):
            let detail = result.error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                : result.error.trimmingCharacters(in: .whitespacesAndNewlines)

            if detail.isEmpty {
                return L10n.format("process.error.nonZeroExit", "Befehl fehlgeschlagen. Status: %d.", result.status)
            }

            return L10n.format("process.error.nonZeroExitWithOutput", "Befehl fehlgeschlagen. Status: %d. Ausgabe: %@", result.status, detail)
        case .timedOut:
            return L10n.string("process.error.timeout", "Befehl wegen Zeitüberschreitung beendet.")
        case .cancelled:
            return L10n.string("process.error.cancelled", "Befehl abgebrochen.")
        }
    }

    var diagnosticsDescription: String {
        switch self {
        case .launchFailed:
            L10n.string("process.diagnostics.launchFailed", "Befehlsprozess konnte nicht gestartet werden; private Details wurden nicht exportiert.")
        case .nonZeroExit(let result):
            L10n.format("process.diagnostics.nonZeroExit", "Befehl fehlgeschlagen. Status: %d. Private Ausgabe wurde nicht exportiert.", result.status)
        case .timedOut:
            L10n.string("process.error.timeout", "Befehl wegen Zeitüberschreitung beendet.")
        case .cancelled:
            L10n.string("process.error.cancelled", "Befehl abgebrochen.")
        }
    }
}
