import Foundation

public enum RecorderAIError: Error, Equatable, Sendable {
    case invalidEndpoint(String)
    case undeclaredCapability(String)
    case invalidConfiguration(String)
    case invalidChunkPlan
    case invalidCheckpoint(String)
    case checkpointConfigurationMismatch
    case invalidAnalysisResult(String)
    case authenticationFailed
    case modelUnavailable
    case providerFailure(statusCode: Int)
    case malformedProviderResponse
}
