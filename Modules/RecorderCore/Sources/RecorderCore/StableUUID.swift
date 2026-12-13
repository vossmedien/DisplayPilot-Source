import CryptoKit
import Foundation

public enum StableUUID {
    public static func derived(from namespace: UUID, discriminator: String) -> UUID {
        var bytes = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        bytes.append(Data(discriminator.utf8))
        let digest = SHA256.hash(data: bytes)
        var uuidBytes = Array(digest.prefix(16))
        uuidBytes[6] = (uuidBytes[6] & 0x0F) | 0x50
        uuidBytes[8] = (uuidBytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            uuidBytes[0], uuidBytes[1], uuidBytes[2], uuidBytes[3],
            uuidBytes[4], uuidBytes[5], uuidBytes[6], uuidBytes[7],
            uuidBytes[8], uuidBytes[9], uuidBytes[10], uuidBytes[11],
            uuidBytes[12], uuidBytes[13], uuidBytes[14], uuidBytes[15]
        ))
    }
}
