import Foundation

@MainActor
extension ClipboardSequentialPasteCoordinator {
    func processNextPasteRequest(
        token: ClipboardSequentialPasteRequestQueue.Token
    ) async {
        guard allowsRuntime(token) else { return }
        guard allowsDestination() else {
            postPassthrough()
            refreshRuntimeHealth()
            return
        }

        var didPostPaste = false
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            guard allowsContinuation(token) else { return }
            let resolvedStack: ClipboardStack?
            if let currentStack {
                resolvedStack = currentStack
            } else {
                resolvedStack = try await repository.activeStack()
            }
            guard allowsContinuation(token) else { return }
            guard var stack = resolvedStack else {
                postPassthrough()
                currentStack = nil
                _ = configureKeyboardForCurrentStack()
                return
            }
            var nextItem: ClipboardItem?
            while stack.isActive, let itemID = stack.nextItemID {
                if let item = try await repository.item(id: itemID) {
                    guard allowsContinuation(token) else { return }
                    nextItem = item
                    break
                }
                guard allowsContinuation(token) else { return }
                stack.advance()
            }
            guard let nextItem else {
                guard allowsContinuation(token) else { return }
                try await repository.deleteStack(id: stack.id)
                guard allowsContinuation(token) else { return }
                currentStack = nil
                postPassthrough()
                _ = configureKeyboardForCurrentStack()
                NotificationCenter.default.post(
                    name: .displayPilotClipboardStackDidChange,
                    object: nil
                )
                return
            }

            guard allowsContinuation(token) else { return }
            try await pasteService.copyOnly(nextItem, asPlainText: false)
            guard allowsContinuation(token) else { return }
            try poster.postPaste()
            didPostPaste = true
            stack.advance()
            if stack.isActive {
                try await repository.saveStack(stack)
                guard allowsContinuation(token) else { return }
                currentStack = stack
            } else {
                try await repository.deleteStack(id: stack.id)
                guard allowsContinuation(token) else { return }
                currentStack = nil
            }
            guard allowsContinuation(token) else { return }
            DisplayPilotLog.clipboard.info(
                "Sequential paste advanced remaining=\(stack.remainingCount, privacy: .public)"
            )
            NotificationCenter.default.post(
                name: .displayPilotClipboardStackDidChange,
                object: nil
            )
            _ = configureKeyboardForCurrentStack()
        } catch is CancellationError {
            return
        } catch {
            guard allowsRuntime(token) else { return }
            if !didPostPaste {
                guard allowsDestination() else { return }
                postPassthrough()
            }
            markFailed()
            DisplayPilotLog.clipboard.error(
                "Sequential paste request failed without content disclosure"
            )
        }
    }
}
