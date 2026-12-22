import AppKit
import Combine
import CryptoKit
import Foundation

@MainActor
extension ClipboardAutoClearCoordinator {
    func scheduleTimedClear(
        for snapshot: ClipboardHygienePasteboardSnapshot,
        hygiene: ClipboardHygieneSettings? = nil
    ) {
        let settings = hygiene ?? settingsStore.settings.clipboard.hygiene
        guard isRunning,
              !isSessionSecuritySuspended,
              featureRuntimeAccessProvider(.clipboardHygiene),
              settings.isTimedAutoClearEnabled,
              snapshot.containsItems
        else { return }
        let containsSecret = settings.usesSensitiveContentDelay
            && snapshot.text.map(secretDetector.containsLikelySecret) == true
        let delay = containsSecret
            ? settings.sensitiveContentDelaySeconds
            : settings.autoClearDelaySeconds
        let observedAt = pendingTimedClear.flatMap {
            $0.identity == snapshot.identity ? $0.observedAt : nil
        } ?? now()
        pendingTimedClear = (snapshot.identity, observedAt)
        let remaining = max(delay - now().timeIntervalSince(observedAt), 0)
        scheduleClearAttempt(for: snapshot, delay: remaining, reason: "configured delay")
    }

    func scheduleAutomaticURLClean(
        _ cleanedText: String,
        for snapshot: ClipboardHygienePasteboardSnapshot,
        delay: TimeInterval = 0
    ) {
        automaticCleanTask?.cancel()
        guard isRunning,
              !isSessionSecuritySuspended,
              featureRuntimeAccessProvider(.clipboardHygiene),
              featureRuntimeAccessProvider(.clipboardCleanURL)
        else {
            automaticCleanTask = nil
            return
        }
        automaticCleanTask = Task { @MainActor [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled,
                  let self,
                  self.isRunning,
                  !self.isSessionSecuritySuspended,
                  self.featureRuntimeAccessProvider(.clipboardHygiene),
                  self.featureRuntimeAccessProvider(.clipboardCleanURL)
            else { return }
            let decision = Self.clearDecision(
                expectedIdentity: snapshot.identity,
                currentIdentity: self.pasteboard.snapshot().identity,
                hasActiveClipboardOperation: self.isClipboardDragActive || self.isClipboardOperationActive()
            )
            switch decision {
            case .unavailable:
                return
            case .stale:
                return
            case .deferForActiveOperation:
                self.scheduleAutomaticURLClean(cleanedText, for: snapshot, delay: 1)
                return
            case .clear:
                break
            }
            guard self.featureRuntimeAccessProvider(.clipboardCleanURL) else { return }
            guard let cleanedSnapshot = self.pasteboard.replaceText(
                cleanedText,
                ifMatches: snapshot.identity
            ) else { return }
            self.lastObservedIdentity = cleanedSnapshot.identity
            self.scheduleTimedClear(for: cleanedSnapshot)
        }
    }

    func scheduleClearAttempt(
        for snapshot: ClipboardHygienePasteboardSnapshot,
        delay: TimeInterval,
        reason: String
    ) {
        clearTask?.cancel()
        guard isRunning,
              !isSessionSecuritySuspended,
              featureRuntimeAccessProvider(.clipboardHygiene)
        else {
            clearTask = nil
            return
        }
        clearTask = Task { @MainActor [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, let self else { return }
            self.attemptClear(snapshot, reason: reason)
        }
    }

    @discardableResult
    func attemptClear(
        _ snapshot: ClipboardHygienePasteboardSnapshot,
        reason: String
    ) -> ClipboardAutoClearDecision {
        guard isRunning,
              !isSessionSecuritySuspended,
              featureRuntimeAccessProvider(.clipboardHygiene)
        else { return .unavailable }
        let decision = Self.clearDecision(
            expectedIdentity: snapshot.identity,
            currentIdentity: pasteboard.snapshot().identity,
            hasActiveClipboardOperation: isClipboardDragActive || isClipboardOperationActive()
        )
        switch decision {
        case .unavailable:
            return decision
        case .stale:
            return decision
        case .deferForActiveOperation:
            scheduleClearAttempt(for: snapshot, delay: 1, reason: reason)
            return decision
        case .clear:
            break
        }
        guard pasteboard.clear(ifMatches: snapshot.identity) else {
            // The pasteboard can change after the preflight snapshot above. Re-read it so
            // callers never treat a losing atomic clear race as a completed clear.
            _ = pasteboard.snapshot()
            return .stale
        }

        pendingTimedClear = nil
        lastObservedIdentity = pasteboard.snapshot().identity
        DisplayPilotLog.clipboard.info("System pasteboard auto-cleared for \(reason, privacy: .public)")
        return decision
    }

    static func clearDecision(
        expectedIdentity: ClipboardHygienePasteboardIdentity,
        currentIdentity: ClipboardHygienePasteboardIdentity,
        hasActiveClipboardOperation: Bool
    ) -> ClipboardAutoClearDecision {
        guard currentIdentity == expectedIdentity else { return .stale }
        return hasActiveClipboardOperation ? .deferForActiveOperation : .clear
    }
}
