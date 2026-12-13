import Foundation

public enum LicenseCoreError: Error, Equatable, Sendable {
    case malformedToken
    case invalidHeader
    case invalidPublicKey
    case invalidSignature
    case invalidIssuer
    case invalidAudience
    case invalidSubject
    case invalidDate(String)
    case unsupportedSchema(Int)
    case productMismatch
    case bindingMismatch
    case invalidChronology
    case invalidLimits
    case updateEligibilityMismatch
    case issuedInFuture
    case expiredUpdateSession
    case invalidUpdateScope
}
