import Foundation

extension SQLiteClipboardRepository {
    func saveStack(_ stack: ClipboardStack) async throws {
        try await withSerializedMutation {
            try await saveStackSerialized(stack)
        }
    }

    func deleteStack(id: String) async throws {
        try await withSerializedMutation {
            try await deleteStackSerialized(id: id)
        }
    }
}
