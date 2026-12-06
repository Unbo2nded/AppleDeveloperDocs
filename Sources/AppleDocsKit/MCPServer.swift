import Foundation

/// An MCP server over stdio: one JSON-RPC message per line in, one per line out.
public final class MCPServer: Sendable {
    /// The server's version, reported to clients. The plugin manifests carry the same number.
    public static let version = "2.1.0"
    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    static let defaultProtocolVersion = "2025-06-18"

    /// What `initialize` returns, apart from the protocol version agreed with the client.
    static let initializeResult: JSON = [
        "capabilities": ["tools": ["listChanged": false]],
        "serverInfo": [
            "name": "apple-docs-mcp", "title": "Apple developer documentation, live (unofficial)", "version": .string(version),
        ],
        "instructions": .string(DocsTools.instructions),
    ]

    /// Everything the plugin's stand-in answers with while the server builds: scripts/server-description.json
    /// is this, printed by `apple-docs-mcp --describe`, and a test keeps the two identical.
    public static func describe() -> JSON {
        [
            "protocolVersions": .array(protocolVersions.map(JSON.string)),
            "defaultProtocolVersion": .string(defaultProtocolVersion),
            "initializeResult": initializeResult,
            "tools": .array(DocsTools.definitions),
        ]
    }

    let tools: DocsTools
    let output = OutputChannel()

    public init(tools: DocsTools) {
        self.tools = tools
    }

    /// Answers one line from the client on stdout.
    public func handle(line: String) async {
        if let reply = await reply(toLine: line) { await output.send(reply) }
    }

    /// The reply one line of input needs: nil for notifications, an array for a batch.
    public func reply(toLine line: String) async -> JSON? {
        let message: JSON
        do {
            message = try JSON(parsing: Data(line.utf8))
        } catch {
            return Self.error(id: .null, code: -32700, message: "Parse error")
        }
        if case .array(let batch) = message {
            var replies: [JSON] = []
            for item in batch {
                if let reply = await reply(to: item) { replies.append(reply) }
            }
            return replies.isEmpty ? nil : .array(replies)
        }
        return await reply(to: message)
    }

    func reply(to message: JSON) async -> JSON? {
        // Notifications, and replies to requests this server never sends, get no answer.
        guard let id = message["id"], id != .null else { return nil }
        guard let method = message["method"]?.string else {
            return message["result"] == nil && message["error"] == nil
                ? Self.error(id: id, code: -32600, message: "Invalid request") : nil
        }
        let params = message["params"]?.object ?? [:]
        switch method {
        case "initialize":
            let requested = params["protocolVersion"]?.string ?? ""
            var result = Self.initializeResult.object ?? [:]
            result["protocolVersion"] =
                .string(Self.protocolVersions.contains(requested) ? requested : Self.defaultProtocolVersion)
            return Self.result(id: id, .object(result))
        case "ping":
            return Self.result(id: id, [:])
        case "tools/list":
            return Self.result(id: id, ["tools": .array(DocsTools.definitions)])
        case "tools/call":
            let name = params["name"]?.string ?? ""
            guard let outcome = await tools.call(name, params["arguments"]?.object ?? [:]) else {
                return Self.error(id: id, code: -32602, message: "Unknown tool: \(name)")
            }
            return Self.result(
                id: id, ["content": [["type": "text", "text": .string(outcome.text)]], "isError": .bool(outcome.isError)])
        default:
            return Self.error(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    static func result(id: JSON, _ result: JSON) -> JSON {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func error(id: JSON, code: Int, message: String) -> JSON {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(code)), "message": .string(message)]]
    }
}

/// Writes whole lines to stdout, one message at a time. FileHandle writes go straight to the pipe.
actor OutputChannel {
    func send(_ message: JSON) {
        var data = message.serialized()
        data.append(0x0A)
        FileHandle.standardOutput.write(data)
    }
}
