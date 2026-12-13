import Foundation

enum AXGeometryRecoveryPolicy {
    static let writeAttempts = 3
    static let writeRetryInterval: TimeInterval = 0.015
    static let writeTolerance: CGFloat = 6
    static let preWriteQuiescenceTimeout: TimeInterval = 0.3
    static let preWriteRequiredQuietInterval: TimeInterval = 0.075
    static let stableApplicationTimeout: TimeInterval = 0.65
    static let minimumStableObservationInterval: TimeInterval = 0.28
    static let requiredStableInterval: TimeInterval = 0.18
    static let earliestStableCorrectionInterval: TimeInterval = 0.14
    static let requiredMismatchQuiescenceInterval: TimeInterval = 0.075
    static let stablePollDuration = Duration.milliseconds(25)
    static let zoomWindowAction = "AXZoomWindow"
    static let transitionPollAttempts = 40
    static let transitionPollInterval: TimeInterval = 0.025
    static let transitionPollDuration = Duration.milliseconds(25)
    static let transitionTolerance: CGFloat = 2
    static let requiredStableSamples = 4
    static let minimumTransitionSettleInterval: TimeInterval = 0.4
}
