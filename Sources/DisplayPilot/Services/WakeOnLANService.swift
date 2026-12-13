import Darwin
import Foundation

struct WakeOnLANService: WakeOnLANSending {
    func wake(macAddress: String, host: String?) throws -> DisplayPowerResult {
        let macBytes = try Self.macBytes(from: macAddress)
        var packet = [UInt8](repeating: 0xFF, count: 6)
        for _ in 0..<16 {
            packet.append(contentsOf: macBytes)
        }

        var didSend = false
        var targets = ["255.255.255.255"]
        if let host, let broadcastAddress = Self.broadcastAddress(for: host) {
            targets.append(broadcastAddress)
        }

        for target in Set(targets) {
            didSend = Self.send(packet: packet, to: target) || didSend
        }

        guard didSend else {
            throw InputSwitchError.wakeOnLANFailed
        }

        return DisplayPowerResult(
            message: L10n.string("power.lg.on.sent", "LG Einschalten per Wake-on-LAN gesendet."),
            clientKey: nil
        )
    }

    func arpMACAddress(for host: String) -> String? {
        Self.arpMACAddress(for: host)
    }

    static func arpMACAddress(for host: String) -> String? {
        let cleanedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedHost.isEmpty else {
            return nil
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/arp")
        process.arguments = ["-n", cleanedHost]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }

        guard process.terminationStatus == 0 else {
            return nil
        }

        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(decoding: data, as: UTF8.self)
        let pattern = #"[0-9a-fA-F]{1,2}(:[0-9a-fA-F]{1,2}){5}"#
        guard let range = output.range(of: pattern, options: .regularExpression) else {
            return nil
        }

        return String(output[range])
    }

    private static func macBytes(from macAddress: String) throws -> [UInt8] {
        let parts = macAddress
            .replacingOccurrences(of: "-", with: ":")
            .split(separator: ":")

        guard parts.count == 6 else {
            throw InputSwitchError.invalidWakeOnLANAddress
        }

        let bytes = parts.compactMap { UInt8($0, radix: 16) }
        guard bytes.count == 6 else {
            throw InputSwitchError.invalidWakeOnLANAddress
        }

        return bytes
    }

    private static func broadcastAddress(for host: String) -> String? {
        let parts = host.split(separator: ".")
        guard parts.count == 4,
              parts.allSatisfy({ UInt8($0) != nil })
        else {
            return nil
        }

        return "\(parts[0]).\(parts[1]).\(parts[2]).255"
    }

    private static func send(packet: [UInt8], to target: String) -> Bool {
        let socketDescriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socketDescriptor >= 0 else {
            return false
        }
        defer {
            close(socketDescriptor)
        }

        var broadcast: Int32 = 1
        setsockopt(
            socketDescriptor,
            SOL_SOCKET,
            SO_BROADCAST,
            &broadcast,
            socklen_t(MemoryLayout<Int32>.size)
        )

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(9).bigEndian
        guard inet_pton(AF_INET, target, &address.sin_addr) == 1 else {
            return false
        }

        let sent = packet.withUnsafeBytes { pointer in
            withUnsafePointer(to: &address) { addressPointer in
                addressPointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    sendto(
                        socketDescriptor,
                        pointer.baseAddress,
                        pointer.count,
                        0,
                        socketAddress,
                        socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }

        return sent == packet.count
    }
}
