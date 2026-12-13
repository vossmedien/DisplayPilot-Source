import Foundation

enum ProjectAssetFilename {
    static func make(_ value: String, sourceExtension: String, outputExtension: String) throws -> String {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 120, name != ".", name != "..",
              name == URL(fileURLWithPath: name).lastPathComponent,
              !name.contains("\\"), !name.contains("\0"), !name.contains("\n"), !name.contains("\r") else {
            throw ProjectAssetError.invalidName
        }
        let suppliedExtension = URL(fileURLWithPath: name).pathExtension.lowercased()
        let isFileExtension = !suppliedExtension.isEmpty &&
            (suppliedExtension == sourceExtension.lowercased() || suppliedExtension == outputExtension.lowercased())
        let stem = isFileExtension ? URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent : name
        guard !stem.isEmpty, stem != ".", stem != ".." else { throw ProjectAssetError.invalidName }
        return outputExtension.isEmpty ? stem : stem + "." + outputExtension
    }

    static func safeExtension(_ value: String) -> String {
        guard value.count <= 16, value.allSatisfy({ $0.isLetter || $0.isNumber }) else { return "" }
        return value.lowercased()
    }
}
