import Foundation
import LocalAuthentication

/// The synchronous invalidation hook also runs directly from task cancellation.
protocol SensitiveClipboardVaultAuthenticatingContext: AnyObject, Sendable {
    func evaluate(reason: String) async throws
    func invalidate()
}

actor SensitiveClipboardVaultAuthenticationSession<Context: SensitiveClipboardVaultAuthenticatingContext> {
    private let makeContext: @Sendable () -> Context
    private let now: @Sendable () -> Date
    private var generation: UInt64 = 0
    private var inFlight: Context?
    private var authenticated: Context?
    private var authenticatedAt: Date?

    init(makeContext: @escaping @Sendable () -> Context, now: @escaping @Sendable () -> Date = { Date() }) {
        self.makeContext = makeContext
        self.now = now
    }

    func context(reason: String) async throws -> Context {
        try Task.checkCancellation()
        if let authenticated, let authenticatedAt, now().timeIntervalSince(authenticatedAt) < 20 {
            return authenticated
        }
        // A newer explicit request owns the prompt. Reentrant clear/new requests
        // invalidate the previous context before it can complete and cache itself.
        clear()
        let token = generation
        let context = makeContext()
        inFlight = context
        do {
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await context.evaluate(reason: reason)
            } onCancel: {
                // Do not wait for an actor hop to dismiss the system prompt.
                context.invalidate()
            }
            try Task.checkCancellation()
            guard generation == token, inFlight === context else { throw CancellationError() }
            inFlight = nil
            authenticated = context
            authenticatedAt = now()
            return context
        } catch {
            context.invalidate()
            if generation == token { clear() }
            throw error
        }
    }

    func clear() {
        generation &+= 1
        inFlight?.invalidate()
        authenticated?.invalidate()
        inFlight = nil
        authenticated = nil
        authenticatedAt = nil
    }
}

/// LAContext supports asynchronous evaluation and invalidation from its caller.
/// Mutable session ownership is isolated by the actor above, never by this wrapper.
final class NativeSensitiveClipboardVaultAuthenticationContext: SensitiveClipboardVaultAuthenticatingContext,
    @unchecked Sendable {
    let value = LAContext()

    init() {
        value.localizedCancelTitle = L10n.string("common.cancel", "Abbrechen")
    }

    func evaluate(reason: String) async throws {
        var policyError: NSError?
        guard value.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            throw policyError ?? SensitiveClipboardVaultError.authenticationUnavailable
        }
        guard try await value.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) else {
            throw SensitiveClipboardVaultError.authenticationFailed
        }
    }

    func invalidate() { value.invalidate() }
}
