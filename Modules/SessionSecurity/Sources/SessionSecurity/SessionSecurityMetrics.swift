public struct SessionSecurityMetrics: Sendable {
    let recordSuspension: @Sendable () -> Void
    let recordResumption: @Sendable () -> Void
    let recordCleanupTimeout: @Sendable () -> Void

    public init(
        recordSuspension: @escaping @Sendable () -> Void,
        recordResumption: @escaping @Sendable () -> Void,
        recordCleanupTimeout: @escaping @Sendable () -> Void
    ) {
        self.recordSuspension = recordSuspension
        self.recordResumption = recordResumption
        self.recordCleanupTimeout = recordCleanupTimeout
    }

    public static let disabled = SessionSecurityMetrics(
        recordSuspension: {},
        recordResumption: {},
        recordCleanupTimeout: {}
    )
}
