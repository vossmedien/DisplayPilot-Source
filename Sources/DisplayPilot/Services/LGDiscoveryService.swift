import Darwin
import Foundation

struct LGDiscoveryResult: Sendable {
    let host: String
    let name: String?
}

struct LGDiscoveryService: LGDiscovering {
    func discover() async throws -> LGDiscoveryResult {
        try await Task.detached(priority: .userInitiated) {
            try discoverLGTV()
        }.value
    }
}

private func discoverLGTV() throws -> LGDiscoveryResult {
    let socketDescriptor = socket(AF_INET, SOCK_DGRAM, 0)
    guard socketDescriptor >= 0 else {
        throw InputSwitchError.lgDiscoveryFailed
    }
    defer {
        close(socketDescriptor)
    }

    var reuse: Int32 = 1
    setsockopt(
        socketDescriptor,
        SOL_SOCKET,
        SO_REUSEADDR,
        &reuse,
        socklen_t(MemoryLayout<Int32>.size)
    )

    var timeout = timeval(tv_sec: 3, tv_usec: 0)
    setsockopt(
        socketDescriptor,
        SOL_SOCKET,
        SO_RCVTIMEO,
        &timeout,
        socklen_t(MemoryLayout<timeval>.size)
    )

    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = in_port_t(1900).bigEndian
    inet_pton(AF_INET, "239.255.255.250", &address.sin_addr)

    let searchTargets = [
        "urn:lge-com:device:tv:1",
        "urn:schemas-upnp-org:device:MediaRenderer:1",
        "ssdp:all"
    ]

    for target in searchTargets {
        let payload = """
        M-SEARCH * HTTP/1.1\r
        HOST: 239.255.255.250:1900\r
        MAN: "ssdp:discover"\r
        MX: 2\r
        ST: \(target)\r
        USER-AGENT: macOS/26 UPnP/1.1 DisplayPilot/0.1\r
        \r

        """

        _ = payload.withCString { pointer in
            withUnsafePointer(to: &address) { addressPointer in
                addressPointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    sendto(
                        socketDescriptor,
                        pointer,
                        strlen(pointer),
                        0,
                        socketAddress,
                        socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }
    }

    let deadline = Date().addingTimeInterval(3.5)
    var buffer = [UInt8](repeating: 0, count: 8192)

    while Date() < deadline {
        var sender = sockaddr_storage()
        var senderLength = socklen_t(MemoryLayout<sockaddr_storage>.size)

        let received = withUnsafeMutablePointer(to: &sender) { senderPointer in
            senderPointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                recvfrom(
                    socketDescriptor,
                    &buffer,
                    buffer.count - 1,
                    0,
                    socketAddress,
                    &senderLength
                )
            }
        }

        guard received > 0 else {
            continue
        }

        let response = String(decoding: buffer.prefix(received), as: UTF8.self)
        guard isLGWebOSResponse(response) else {
            continue
        }

        guard let host = host(from: sender) else {
            continue
        }

        return LGDiscoveryResult(host: host, name: friendlyName(from: response))
    }

    throw InputSwitchError.lgDiscoveryFailed
}

private func isLGWebOSResponse(_ response: String) -> Bool {
    let lowercased = response.lowercased()
    return lowercased.contains("lge") ||
        lowercased.contains("webos") ||
        lowercased.contains("urn:lge-com:device:tv") ||
        lowercased.contains("lg smart")
}

private func friendlyName(from response: String) -> String? {
    let headers = response
        .split(separator: "\n")
        .map { line -> String in
            line.trimmingCharacters(in: .whitespacesAndNewlines)
        }

    for header in headers {
        let lowercased = header.lowercased()
        if lowercased.hasPrefix("server:") || lowercased.hasPrefix("usn:") {
            return String(header.dropFirst(header.firstIndex(of: ":").map { header.distance(from: header.startIndex, to: $0) + 1 } ?? 0))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    return nil
}

private func host(from sender: sockaddr_storage) -> String? {
    var sender = sender
    var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let senderLength = socklen_t(sender.ss_len)
    let result = withUnsafePointer(to: &sender) { senderPointer in
        senderPointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
            getnameinfo(
                socketAddress,
                senderLength,
                &hostBuffer,
                socklen_t(hostBuffer.count),
                nil,
                0,
                NI_NUMERICHOST
            )
        }
    }

    guard result == 0 else {
        return nil
    }

    let length = hostBuffer.firstIndex(of: 0) ?? hostBuffer.count
    return String(decoding: hostBuffer.prefix(length).map { UInt8(bitPattern: $0) }, as: UTF8.self)
}
