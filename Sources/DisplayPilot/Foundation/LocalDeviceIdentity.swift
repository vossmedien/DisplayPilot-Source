import Darwin
import Foundation
import SystemConfiguration

struct LocalDeviceIdentity: Equatable, Sendable {
    let identifier: String
    let name: String

    static let current = resolve(
        computerName: configuredComputerName(),
        localHostName: configuredLocalHostName(),
        kernelHostName: nonResolvingKernelHostName()
    )

    static func resolve(
        computerName: String?,
        localHostName: String?,
        kernelHostName: String?
    ) -> LocalDeviceIdentity {
        let computerName = normalizedName(computerName)
        let localHostName = normalizedName(localHostName)
        let kernelHostName = normalizedName(kernelHostName)
        let rawIdentifier = kernelHostName ?? localHostName ?? computerName ?? "local-mac"
        let allowedCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let sanitizedIdentifier = rawIdentifier.unicodeScalars.map { scalar in
            allowedCharacters.contains(scalar) ? Character(scalar).description : "-"
        }.joined()
        let identifier = sanitizedIdentifier.isEmpty ? "local-mac" : sanitizedIdentifier

        return LocalDeviceIdentity(
            identifier: identifier,
            name: computerName ?? localHostName ?? kernelHostName ?? "Mac"
        )
    }

    private static func configuredComputerName() -> String? {
        SCDynamicStoreCopyComputerName(nil, nil).map { $0 as String }
    }

    private static func configuredLocalHostName() -> String? {
        SCDynamicStoreCopyLocalHostName(nil).map { $0 as String }
    }

    private static func nonResolvingKernelHostName() -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXHOSTNAMELEN))
        let result = buffer.withUnsafeMutableBufferPointer { pointer in
            gethostname(pointer.baseAddress, pointer.count)
        }
        guard result == 0 else { return nil }
        buffer[buffer.count - 1] = 0
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func normalizedName(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
