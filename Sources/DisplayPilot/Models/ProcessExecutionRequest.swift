import Foundation

struct ProcessExecutionRequest: Sendable {
    static let defaultMaximumOutputBytes = 64 * 1_024

    let executableURL: URL
    let arguments: [String]
    let environment: [String: String]?
    let currentDirectoryURL: URL?
    let timeoutSeconds: Double
    let maximumOutputBytes: Int
    let standardInput: Data?

    init(
        executableURL: URL,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        currentDirectoryURL: URL? = nil,
        timeoutSeconds: Double = 30,
        maximumOutputBytes: Int = defaultMaximumOutputBytes,
        standardInput: Data? = nil
    ) {
        self.executableURL = executableURL
        self.arguments = arguments
        self.environment = environment
        self.currentDirectoryURL = currentDirectoryURL
        self.timeoutSeconds = timeoutSeconds
        self.maximumOutputBytes = maximumOutputBytes
        self.standardInput = standardInput
    }
}

enum AutomationCommandPolicy {
    static let maximumTimeoutSeconds: Double = 120
    static let maximumArgumentCount = 64
    static let maximumArgumentLength = 4_096

    private static let blockedExecutableNames: Set<String> = [
        "bash", "dash", "env", "fish", "node", "osascript", "perl", "python", "python3",
        "ruby", "sh", "swift", "xargs", "zsh"
    ]

    static func executionRequest(for command: AutomationCommand) throws -> ProcessExecutionRequest {
        guard !command.requiresReview else {
            throw AutomationCommandPolicyError.legacyCommandRequiresReview
        }

        let path = command.executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            throw AutomationCommandPolicyError.missingExecutable
        }
        guard path.hasPrefix("/"), !path.contains("\0"), !path.contains("\n"), path.count <= 1_024 else {
            throw AutomationCommandPolicyError.invalidExecutablePath
        }

        let executableURL = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        guard !blockedExecutableNames.contains(executableURL.lastPathComponent.lowercased()) else {
            throw AutomationCommandPolicyError.blockedExecutable
        }
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw AutomationCommandPolicyError.executableUnavailable
        }
        guard command.arguments.count <= maximumArgumentCount,
              command.arguments.allSatisfy({ !$0.contains("\0") && $0.count <= maximumArgumentLength })
        else {
            throw AutomationCommandPolicyError.invalidArguments
        }
        guard (1...maximumTimeoutSeconds).contains(command.timeoutSeconds) else {
            throw AutomationCommandPolicyError.invalidTimeout
        }

        return ProcessExecutionRequest(
            executableURL: executableURL,
            arguments: command.arguments,
            environment: [
                "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                "LANG": "en_US.UTF-8",
                "PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            ],
            currentDirectoryURL: FileManager.default.homeDirectoryForCurrentUser,
            timeoutSeconds: command.timeoutSeconds
        )
    }
}

enum AutomationCommandPolicyError: LocalizedError, Equatable {
    case legacyCommandRequiresReview
    case missingExecutable
    case invalidExecutablePath
    case blockedExecutable
    case executableUnavailable
    case invalidArguments
    case invalidTimeout

    var errorDescription: String? {
        switch self {
        case .legacyCommandRequiresReview:
            L10n.string("automation.command.error.legacy", "Alte Shell-Aktion gesperrt. Bitte als sicheren Befehl neu konfigurieren.")
        case .missingExecutable:
            L10n.string("automation.command.error.missingExecutable", "Für die Befehlsaktion fehlt ein ausführbares Programm.")
        case .invalidExecutablePath:
            L10n.string("automation.command.error.invalidPath", "Der Programmpfad muss ein gültiger absoluter Pfad sein.")
        case .blockedExecutable:
            L10n.string("automation.command.error.blocked", "Shells und Interpreter sind für Befehlsaktionen gesperrt.")
        case .executableUnavailable:
            L10n.string("automation.command.error.unavailable", "Das angegebene Programm ist nicht vorhanden oder nicht ausführbar.")
        case .invalidArguments:
            L10n.string("automation.command.error.arguments", "Die Argumentliste ist ungültig oder zu groß.")
        case .invalidTimeout:
            L10n.string("automation.command.error.timeout", "Der Timeout muss zwischen 1 und 120 Sekunden liegen.")
        }
    }
}
