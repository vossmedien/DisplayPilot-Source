import CryptoKit
import Foundation

extension ClipboardSyncCryptoService {
    func decodedRecoveryKey(_ value: String) throws -> Data {
        let normalized = value.replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decoded = decodeHex(normalized),
              decoded.count == Self.keyByteCount + Self.checksumByteCount
        else { throw ClipboardSyncError.invalidRecoveryCode }
        let key = decoded.prefix(Self.keyByteCount)
        let checksum = decoded.suffix(Self.checksumByteCount)
        guard Data(checksum) == Data(SHA256.hash(data: key).prefix(Self.checksumByteCount)) else {
            throw ClipboardSyncError.invalidRecoveryCode
        }
        return Data(key)
    }

    func decodeHex(_ value: String) -> Data? {
        guard value.count.isMultiple(of: 2), value.allSatisfy(\.isHexDigit) else { return nil }
        var data = Data()
        var index = value.startIndex
        while index < value.endIndex {
            let next = value.index(index, offsetBy: 2)
            guard let byte = UInt8(value[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    func grouped(_ value: String) -> String {
        stride(from: 0, to: value.count, by: 4).map { offset in
            let start = value.index(value.startIndex, offsetBy: offset)
            let end = value.index(start, offsetBy: min(4, value.count - offset))
            return String(value[start..<end])
        }.joined(separator: "-")
    }

    func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
