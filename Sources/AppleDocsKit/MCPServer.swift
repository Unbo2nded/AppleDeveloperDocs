import Foundation

/// An MCP server over stdio: one JSON-RPC message per line in, one per line out.
public final class MCPServer: Sendable {
    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    let tools: DocsTools
    let output = OutputChannel()

    public init(tools: DocsTools) {
        self.tools = tools
    }

    public func handle(line: String) async {
        let message: JSON
        do {
            message = try JSON(parsing: Data(line.utf8))
        } catch {
            await output.send(Self.error(id: .null, code: -32700, message: "Parse error"))
            return
        }
        if case .array(let batch) = message {
            for item in batch { await handle(message: item) }
        } else {
            await handle(message: message)
        }
    }

    func handle(message: JSON) async {
        // Responses and notifications get no reply.
        guard let method = message["method"]?.string, let id = message["id"], id != .null else { return }
        let params = message["params"]?.object ?? [:]
        let reply: JSON
        switch method {
        case "initialize":
            let requested = params["protocolVersion"]?.string ?? ""
            let version = Self.protocolVersions.contains(requested) ? requested : "2025-06-18"
            reply = Self.result(
                id: id,
                [
                    "protocolVersion": .string(version),
                    "capabilities": ["tools": ["listChanged": false]],
                    "serverInfo": [
                        "name": "apple-docs-mcp", "title": "Apple developer documentation, live", "version": "1.0.0",
                    ],
                    "instructions": .string(DocsTools.instructions),
                ])
        case "ping":
            reply = Self.result(id: id, [:])
        case "tools/list":
            reply = Self.result(id: id, ["tools": .array(DocsTools.definitions)])
        case "tools/call":
            let name = params["name"]?.string ?? ""
            if let outcome = await tools.call(name, params["arguments"]?.object ?? [:]) {
                reply = Self.result(
                    id: id,
                    ["content": [["type": "text", "text": .string(outcome.text)]], "isError": .bool(outcome.isError)])
            } else {
                reply = Self.error(id: id, code: -32602, message: "Unknown tool: \(name)")
            }
        default:
            reply = Self.error(id: id, code: -32601, message: "Method not found: \(method)")
        }
        await output.send(reply)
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
