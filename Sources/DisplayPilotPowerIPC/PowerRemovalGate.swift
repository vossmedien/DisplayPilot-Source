import Foundation

/// Whether the helper refuses new sessions because it is being removed. The
/// intent belongs to the connection that asked: a removal that did not
/// complete must not block sessions until the helper restarts.
public struct PowerRemovalGate: Sendable {
    private var requester: UUID?
    private var isTerminating = false

    public init() {}

    public var isRemoving: Bool { isTerminating || requester != nil }

    public mutating func begin(requestedBy connectionID: UUID) { requester = connectionID }

    public mutating func abandon() { requester = nil }

    /// The app drops its connection before unregistering; if unregistering
    /// then fails, the helper keeps running and has to work again.
    public mutating func disconnected(_ connectionID: UUID) {
        if requester == connectionID { requester = nil }
    }

    /// SIGTERM: the process is going away, nothing reopens it.
    public mutating func terminate() { isTerminating = true }
}
