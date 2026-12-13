import Foundation
import Security

public enum PowerHelperIdentity {
    public static let teamID = "UNCONFIGURED-TEAM"
    public static let helperSuffix = ".power-helper"
    public static let appIdentifiers: Set<String> = [
        "de.vossmedien.DisplayPilot", "de.vossmedien.DisplayPilot.internal", "de.vossmedien.DisplayPilot.qa"
    ]

    public static func requirement(identifier: String) throws -> String {
        let appID = identifier.hasSuffix(helperSuffix)
            ? String(identifier.dropLast(helperSuffix.count)) : identifier
        guard appIdentifiers.contains(appID) else { throw PowerHelperFailure.signatureInvalid }
        return "anchor apple generic and identifier \"\(identifier)\" " +
            "and certificate leaf[subject.OU] = \"\(teamID)\" " +
            "and !(entitlement[\"com.apple.security.get-task-allow\"] exists)"
    }

    /// A signed helper cannot obtain its trusted client identity from a caller or an unsigned file.
    public static func ownIdentifier() throws -> String {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else {
            throw PowerHelperFailure.signatureInvalid
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            throw PowerHelperFailure.signatureInvalid
        }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let values = information as? [String: Any],
              let identifier = values[kSecCodeInfoIdentifier as String] as? String,
              values[kSecCodeInfoTeamIdentifier as String] as? String == teamID
        else { throw PowerHelperFailure.signatureInvalid }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(try Self.requirement(identifier: identifier) as CFString, [], &requirement) == errSecSuccess,
              let requirement,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess
        else { throw PowerHelperFailure.signatureInvalid }
        return identifier
    }
}
