import Foundation

actor ClipboardMCPServer {
    static let protocolVersion = "2025-11-25"

    let repository: (any ClipboardRepositoryAccess)?
    private let forwardTool: (@Sendable (Data) async throws -> Data)?
    private var clientName = "MCP client"
    private let accessAllowed: @Sendable () async -> Bool
    private let input: FileHandle
    private let output: FileHandle

    init(
        repository: any ClipboardRepositoryAccess,
        isEnabled: Bool,
        input: FileHandle = .standardInput,
        output: FileHandle = .standardOutput
    ) {
        self.repository = repository
        self.forwardTool = nil
        self.accessAllowed = { isEnabled }
        self.input = input
        self.output = output
    }

    init(
        repository: any ClipboardRepositoryAccess,
        accessAllowed: @escaping @Sendable () async -> Bool,
        input: FileHandle = .standardInput,
        output: FileHandle = .standardOutput
    ) {
        self.repository = repository
        self.forwardTool = nil
        self.accessAllowed = accessAllowed
        self.input = input
        self.output = output
    }

    init(
        forwardTool: @escaping @Sendable (Data) async throws -> Data,
        input: FileHandle = .standardInput,
        output: FileHandle = .standardOutput
    ) {
        self.repository = nil
        self.forwardTool = forwardTool
        self.accessAllowed = { true }
        self.input = input
        self.output = output
    }

    func run() async {
        do { try await repository?.prepare() }
        catch { return }
        var buffer = Data()
        var discardingOversizedLine = false
        while !Task.isCancelled {
            let data = input.availableData
            guard !data.isEmpty else { return }
            buffer.append(data)
            if discardingOversizedLine {
                guard let newline = buffer.firstIndex(of: 0x0A) else { buffer.removeAll(); continue }
                buffer.removeSubrange(...newline)
                discardingOversizedLine = false
            }
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[..<newline]
                buffer.removeSubrange(...newline)
                guard !line.isEmpty, line.count <= 65_536 else { continue }
                await handle(Data(line))
            }
            if buffer.count > 65_536 { buffer.removeAll(); discardingOversizedLine = true }
        }
    }

    private func handle(_ data: Data) async {
        guard let request = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else {
            write(error: -32700, message: "Parse error", id: nil)
            return
        }
        let id = request["id"]
        guard id != nil else { return }
        do {
            let result = try await result(for: method, params: request["params"] as? [String: Any] ?? [:])
            write(result: result, id: id)
        } catch let error as ClipboardMCPError {
            write(error: error.code, message: error.message, id: id)
        } catch {
            write(error: -32603, message: "Internal error", id: id)
        }
    }

    private func result(for method: String, params: [String: Any]) async throws -> [String: Any] {
        switch method {
        case "initialize":
            let info = params["clientInfo"] as? [String: Any]
            clientName = ClipboardAgentInput.displayText(info?["name"] as? String ?? "MCP client", limit: 80)
            return [
                "protocolVersion": Self.protocolVersion,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "displaypilot-clipboard", "version": appVersion]
            ]
        case "ping":
            return [:]
        case "tools/list":
            return ["tools": ClipboardMCPToolCatalog.definitions]
        case "tools/call":
            guard await accessAllowed() else { throw ClipboardMCPError.accessDisabled }
            guard let name = params["name"] as? String else { throw ClipboardMCPError.invalidParameters }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            try ClipboardAgentInput.validate(name: name, arguments: arguments)
            if let forwardTool {
                let request = ClipboardAgentRequest(
                    name: name,
                    arguments: try JSONSerialization.data(withJSONObject: arguments),
                    clientName: clientName
                )
                let data = try await forwardTool(JSONEncoder().encode(request))
                guard let response = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw ClipboardMCPError.appUnavailable
                }
                return response
            }
            let response = try await call(
                name: name,
                arguments: params["arguments"] as? [String: Any] ?? [:]
            )
            guard await accessAllowed() else { throw ClipboardMCPError.accessDisabled }
            return response
        default:
            throw ClipboardMCPError.methodNotFound
        }
    }

    /// Used only behind the app broker's connection, runtime and consent checks.
    func executeSharedTool(name: String, arguments: Data) async throws -> Data {
        guard let value = try JSONSerialization.jsonObject(with: arguments) as? [String: Any] else {
            throw ClipboardMCPError.invalidParameters
        }
        try ClipboardAgentInput.validate(name: name, arguments: value)
        let response = try await call(name: name, arguments: value)
        return try JSONSerialization.data(withJSONObject: response)
    }

    private func call(name: String, arguments: [String: Any]) async throws -> [String: Any] {
        guard let repository else { throw ClipboardMCPError.appUnavailable }
        let sharedCollections = try await repository.collections().filter(\.isSharedWithMCP)
        switch name {
        case "list_clipboard_collections":
            return toolResult(sharedCollections.map { ["id": $0.id, "name": $0.name] })
        case "list_clipboard_snippets":
            return try await listSnippets(arguments: arguments, sharedCollections: sharedCollections)
        case "get_clipboard_snippet":
            return try await getSnippet(arguments: arguments, sharedCollections: sharedCollections)
        default:
            throw ClipboardMCPError.methodNotFound
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private func write(result: [String: Any], id: Any?) {
        write(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result])
    }

    private func write(error code: Int, message: String, id: Any?) {
        write(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }

    private func write(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        try? output.write(contentsOf: data)
    }
}

struct ClipboardMCPError: Error {
    let code: Int
    let message: String

    static let accessDisabled = Self(code: -32001, message: "Clipboard MCP access is disabled in DisplayPilot settings.")
    static let invalidParameters = Self(code: -32602, message: "Invalid parameters")
    static let methodNotFound = Self(code: -32601, message: "Method not found")
    static let notFound = Self(code: -32004, message: "Shared snippet not found")
}
