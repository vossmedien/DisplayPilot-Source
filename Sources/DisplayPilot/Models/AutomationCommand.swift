import Foundation

struct AutomationCommand: Codable, Equatable, Sendable, ExpressibleByStringLiteral {
    static let currentSchemaVersion = 1
    static let empty = AutomationCommand(executablePath: "", arguments: [])

    var schemaVersion: Int
    var executablePath: String
    var arguments: [String]
    var timeoutSeconds: Double
    var requiresReview: Bool

    init(
        executablePath: String,
        arguments: [String] = [],
        timeoutSeconds: Double = 15,
        requiresReview: Bool = false
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.executablePath = executablePath
        self.arguments = arguments
        self.timeoutSeconds = timeoutSeconds
        self.requiresReview = requiresReview
    }

    init(stringLiteral value: String) {
        self.init(legacyShellText: value)
    }

    init(from decoder: Decoder) throws {
        if let legacyText = try? decoder.singleValueContainer().decode(String.self) {
            self.init(legacyShellText: legacyText)
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.init(
            executablePath: try container.decodeIfPresent(String.self, forKey: .executablePath) ?? "",
            arguments: try container.decodeIfPresent([String].self, forKey: .arguments) ?? [],
            timeoutSeconds: try container.decodeIfPresent(Double.self, forKey: .timeoutSeconds) ?? 15,
            requiresReview: try container.decodeIfPresent(Bool.self, forKey: .requiresReview) ?? false
        )
        self.schemaVersion = schemaVersion
    }

    private init(legacyShellText: String) {
        self.init(
            executablePath: "",
            arguments: [],
            requiresReview: !legacyShellText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
    }
}
