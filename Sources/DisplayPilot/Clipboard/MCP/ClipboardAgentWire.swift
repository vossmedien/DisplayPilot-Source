import Foundation

@objc protocol ClipboardAgentXPCProtocol {
    func call(_ request: Data, reply: @escaping (Data) -> Void)
}

struct ClipboardAgentRequest: Codable, Sendable {
    var name: String
    var arguments: Data
    var clientName: String
}

struct ClipboardAgentWireReply: Codable, Sendable {
    var result: Data?
    var errorCode: Int?
    var errorMessage: String?

    static func failure(_ error: ClipboardMCPError) -> Self {
        Self(errorCode: error.code, errorMessage: error.message)
    }
}

extension ClipboardMCPError {
    static let appUnavailable = Self(code: -32002, message: "Open the matching installed DisplayPilot app to use agent access.")
    static let denied = Self(code: -32003, message: "Agent access was denied, expired or revoked.")
    static let busy = Self(code: -32005, message: "Another agent request is pending. Try again later.")
    static let unsupportedContent = Self(code: -32006, message: "This entry cannot be exposed as bounded text.")
}

enum ClipboardAgentEncoding {
    static func toolResult(_ value: Any) throws -> Data {
        let text = String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), as: UTF8.self)
        return try JSONSerialization.data(withJSONObject: [
            "content": [["type": "text", "text": text]], "structuredContent": value, "isError": false
        ])
    }
}
