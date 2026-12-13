import CryptoKit
import Foundation
import XCTest
@testable import DisplayPilot

@MainActor
final class SensitiveClipboardVaultAuthenticationSessionTests: XCTestCase {
    func testClearInvalidatesPendingPromptAndRejectsLateSuccess() async throws {
        let first = VaultAuthenticationTestContext(), next = VaultAuthenticationTestContext()
        let factory = VaultAuthenticationContextFactory([first, next])
        let session = SensitiveClipboardVaultAuthenticationSession(makeContext: { factory.make() })
        let pending = Task { try await session.context(reason: "Synthetic unlock") }
        await first.evaluation.waitUntilEntered()

        await session.clear()
        XCTAssertGreaterThan(first.invalidationCount, 0)
        await first.evaluation.complete(.success(()))
        do {
            _ = try await pending.value
            XCTFail("Cleared authentication must not accept a late success")
        } catch is CancellationError { /* Expected stale generation. */ }

        let retry = Task { try await session.context(reason: "Explicit retry") }
        await next.evaluation.waitUntilEntered()
        await next.evaluation.complete(.success(()))
        let authorized = try await retry.value
        XCTAssertTrue(authorized === next)
        XCTAssertEqual(factory.creationCount, 2)
        await session.clear()
    }

    func testTaskCancellationInvalidatesPendingPromptBeforeItsReplyArrives() async throws {
        let context = VaultAuthenticationTestContext()
        let session = SensitiveClipboardVaultAuthenticationSession(makeContext: { context })
        let pending = Task { try await session.context(reason: "Synthetic cancelled unlock") }
        await context.evaluation.waitUntilEntered()

        pending.cancel()
        await fulfillment(of: [context.invalidated], timeout: 1)
        XCTAssertGreaterThan(context.invalidationCount, 0)
        // This fake deliberately returns success despite invalidation/cancellation.
        await context.evaluation.complete(.success(()))
        do {
            _ = try await pending.value
            XCTFail("Cancelled authentication must not accept a late success")
        } catch is CancellationError { /* Expected cancelled caller. */ }
    }

    func testOldFailureCannotClearANewerAuthenticatedSession() async throws {
        let old = VaultAuthenticationTestContext(), current = VaultAuthenticationTestContext()
        let factory = VaultAuthenticationContextFactory([old, current])
        let session = SensitiveClipboardVaultAuthenticationSession(makeContext: { factory.make() })
        let obsolete = Task { try await session.context(reason: "First request") }
        await old.evaluation.waitUntilEntered()
        let replacement = Task { try await session.context(reason: "New explicit request") }
        await current.evaluation.waitUntilEntered()
        XCTAssertGreaterThan(old.invalidationCount, 0)
        await current.evaluation.complete(.success(()))
        let authorized = try await replacement.value
        XCTAssertTrue(authorized === current)

        await old.evaluation.complete(.failure(.rejected))
        do {
            _ = try await obsolete.value
            XCTFail("Expected the old authentication failure")
        } catch VaultAuthenticationTestError.rejected { /* Expected old result. */ }
        let reused = try await session.context(reason: "Reuse current session")
        XCTAssertTrue(reused === current)
        XCTAssertEqual(current.invalidationCount, 0)
        XCTAssertEqual(factory.creationCount, 2)
        await session.clear()
    }

    func testReuseExpiresAtTwentySecondsAndReadsDoNotExtendIt() async throws {
        let first = VaultAuthenticationTestContext(), next = VaultAuthenticationTestContext()
        let factory = VaultAuthenticationContextFactory([first, next])
        let clock = VaultAuthenticationTestClock()
        let session = SensitiveClipboardVaultAuthenticationSession(
            makeContext: { factory.make() }, now: { clock.now() }
        )
        let opening = Task { try await session.context(reason: "Initial authentication") }
        await first.evaluation.waitUntilEntered()
        await first.evaluation.complete(.success(()))
        _ = try await opening.value

        clock.set(119.999)
        let reused = try await session.context(reason: "Reuse before expiry")
        XCTAssertTrue(reused === first)
        XCTAssertEqual(factory.creationCount, 1)
        clock.set(120)
        let expired = Task { try await session.context(reason: "Expired authentication") }
        await next.evaluation.waitUntilEntered()
        XCTAssertGreaterThan(first.invalidationCount, 0)
        await next.evaluation.complete(.success(()))
        let renewed = try await expired.value
        XCTAssertTrue(renewed === next)
        XCTAssertEqual(factory.creationCount, 2)
        await session.clear()
    }

    func testBatchDeletionAuthenticatesOnceAndPreservesUnselectedAndConcurrentCapture() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = BatchDeletionKeyProvider()
        let service = SensitiveClipboardVaultService(
            keyProvider: provider, sealingKeyProvider: provider,
            vaultURL: root.appendingPathComponent("legacy"), sealedVaultURL: root.appendingPathComponent("sealed")
        )
        var records: [SensitiveClipboardVaultRecord] = []
        for text in ["first", "second", "retained"] {
            records.append(try await service.saveAutomatically(text: text, title: "Test", sourceExtensionID: "test"))
        }
        let deletion = Task { try await service.deleteRecords(ids: Set(records.prefix(2).map(\.id)), reason: "Synthetic batch") }
        await provider.opening.waitUntilEntered()
        let concurrent = try await service.saveAutomatically(text: "concurrent", title: "Test", sourceExtensionID: "test")
        await provider.opening.complete(.success(()))
        try await deletion.value
        let authentications = await provider.authenticationCount
        XCTAssertEqual(authentications, 1)
        let remaining = try await service.records(reason: "Verify")
        XCTAssertEqual(Set(remaining.map(\.id)), [records[2].id, concurrent.id])
        let bytes = try Data(contentsOf: root.appendingPathComponent("sealed"))
        XCTAssertNil(bytes.range(of: Data(concurrent.text.utf8)))
    }

    func testLockAndCancellationDuringBatchAuthenticationCannotWriteAfterTheBoundary() async throws {
        for locks in [true, false] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let provider = BatchDeletionKeyProvider()
            let sealedURL = root.appendingPathComponent("sealed")
            let service = SensitiveClipboardVaultService(
                keyProvider: provider, sealingKeyProvider: provider,
                vaultURL: root.appendingPathComponent("legacy"), sealedVaultURL: sealedURL
            )
            let own = try await service.saveAutomatically(text: "unchanged", title: "Test", sourceExtensionID: "test")
            let before = try Data(contentsOf: sealedURL)
            let deletion = Task { try await service.deleteRecords(ids: [own.id], reason: "Synthetic boundary") }
            await provider.opening.waitUntilEntered()
            if locks { await service.lock() } else { deletion.cancel() }
            await provider.opening.complete(.success(()))
            do {
                try await deletion.value
                XCTFail("Late batch authentication must not cross lock/cancel")
            } catch is CancellationError { /* Expected invalidated operation. */ }
            XCTAssertEqual(try Data(contentsOf: sealedURL), before)
            let snapshot = try await service.recordsIfUnlocked()
            XCTAssertNil(snapshot)
        }
    }

    func testFailedAuthenticationIsInvalidatedAndRequiresANewContext() async throws {
        let first = VaultAuthenticationTestContext(), next = VaultAuthenticationTestContext()
        let factory = VaultAuthenticationContextFactory([first, next])
        let session = SensitiveClipboardVaultAuthenticationSession(makeContext: { factory.make() })
        let failed = Task { try await session.context(reason: "Synthetic failure") }
        await first.evaluation.waitUntilEntered()
        await first.evaluation.complete(.failure(.rejected))
        do {
            _ = try await failed.value
            XCTFail("Expected failed authentication")
        } catch VaultAuthenticationTestError.rejected { /* Expected provider failure. */ }
        XCTAssertGreaterThan(first.invalidationCount, 0)

        let retry = Task { try await session.context(reason: "Explicit retry") }
        await next.evaluation.waitUntilEntered()
        await next.evaluation.complete(.success(()))
        let authorized = try await retry.value
        XCTAssertTrue(authorized === next)
        await session.clear()
        XCTAssertGreaterThan(next.invalidationCount, 0)
    }
}

private enum VaultAuthenticationTestError: Error, Sendable { case rejected }

private final class VaultAuthenticationTestContext: SensitiveClipboardVaultAuthenticatingContext, @unchecked Sendable {
    let evaluation = VaultAuthenticationTestEvaluation()
    let invalidated = XCTestExpectation(description: "Authentication context invalidated")
    private let lock = NSLock()
    private var invalidations = 0
    var invalidationCount: Int { lock.withLock { invalidations } }
    func evaluate(reason _: String) async throws { try await evaluation.waitForReply() }
    func invalidate() {
        let first = lock.withLock { invalidations += 1; return invalidations == 1 }
        if first { invalidated.fulfill() }
    }
}

private actor VaultAuthenticationTestEvaluation {
    private var entered = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var reply: CheckedContinuation<Void, any Error>?
    func waitForReply() async throws {
        entered = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
        try await withCheckedThrowingContinuation { reply = $0 }
    }
    func waitUntilEntered() async {
        if !entered { await withCheckedContinuation { waiters.append($0) } }
    }
    func complete(_ result: Result<Void, VaultAuthenticationTestError>) {
        guard let reply else { preconditionFailure("Authentication evaluation has not started") }
        self.reply = nil
        switch result {
        case .success: reply.resume()
        case .failure(let error): reply.resume(throwing: error)
        }
    }
}

private final class VaultAuthenticationContextFactory: @unchecked Sendable {
    private let lock = NSLock()
    private var contexts: [VaultAuthenticationTestContext]
    private var created = 0
    init(_ contexts: [VaultAuthenticationTestContext]) { self.contexts = contexts }
    var creationCount: Int { lock.withLock { created } }
    func make() -> VaultAuthenticationTestContext {
        lock.withLock {
            precondition(!contexts.isEmpty, "Unexpected extra authentication request")
            created += 1
            return contexts.removeFirst()
        }
    }
}

private final class VaultAuthenticationTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var timestamp: TimeInterval = 100
    func now() -> Date { lock.withLock { Date(timeIntervalSince1970: timestamp) } }
    func set(_ timestamp: TimeInterval) { lock.withLock { self.timestamp = timestamp } }
}

private actor BatchDeletionKeyProvider: SensitiveClipboardVaultKeyProviding, SensitiveClipboardVaultSealingKeyProviding {
    let opening = VaultAuthenticationTestEvaluation()
    private let privateKey = P256.KeyAgreement.PrivateKey()
    private(set) var authenticationCount = 0
    func sealingPublicKeyDER() -> Data { privateKey.publicKey.derRepresentation }
    func authenticatedKey(reason: String) -> SymmetricKey { SymmetricKey(size: .bits256) }
    func authenticatedOpeningPrivateKey(reason: String) async throws -> Data {
        authenticationCount += 1
        if authenticationCount == 1 { try await opening.waitForReply() }
        return privateKey.rawRepresentation
    }
}
