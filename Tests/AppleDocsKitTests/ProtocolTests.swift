import Foundation
import Testing

@testable import AppleDocsKit

/// The JSON-RPC exchange a client has with the server. None of these reach the network.
@Suite struct ProtocolTests {
    let server = MCPServer(tools: DocsTools())

    func reply(_ line: String) async throws -> JSON {
        try #require(await server.reply(toLine: line))
    }

    @Test func initializeAgreesOnAVersionAndDescribesTheServer() async throws {
        let reply = try await reply(
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#)
        let result = try #require(reply["result"])
        #expect(reply["id"] == 1)
        #expect(result["protocolVersion"] == "2025-06-18")
        #expect(result["serverInfo"]?["version"]?.string == MCPServer.version)
        #expect(result["capabilities"]?["tools"] != nil)
        #expect((result["instructions"]?.string ?? "").count < 4_096)  // Claude Code cuts instructions there
    }

    @Test func anUnknownProtocolVersionGetsTheServersOwn() async throws {
        let reply = try await reply(
            #"{"jsonrpc":"2.0","id":"a","method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#)
        #expect(reply["id"] == "a")
        #expect(reply["result"]?["protocolVersion"]?.string == MCPServer.defaultProtocolVersion)
    }

    @Test func listsTheSixToolsWithSchemas() async throws {
        let reply = try await reply(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let tools = reply["result"]?["tools"]?.items ?? []
        #expect(
            tools.compactMap { $0["name"]?.string }.sorted() == [
                "list_apple_technologies", "list_wwdc_videos", "read_apple_doc", "read_wwdc_video",
                "search_apple_docs", "swift_evolution",
            ])
        for tool in tools {
            let summary = tool["description"]?.string ?? ""
            #expect(tool["inputSchema"]?["type"] == "object")
            #expect(tool["annotations"]?["readOnlyHint"] == true)
            #expect(summary.count > 40)
        }
    }

    @Test func notificationsGetNoReply() async {
        #expect(await server.reply(toLine: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(await server.reply(toLine: #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{}}"#) == nil)
    }

    @Test func pingAnswersWithAnEmptyResult() async throws {
        let reply = try await reply(#"{"jsonrpc":"2.0","id":3,"method":"ping"}"#)
        #expect(reply["result"] == [:])
    }

    @Test func errorsUseJSONRPCCodes() async throws {
        #expect(try await reply("not json")["error"]?["code"] == -32700)
        #expect(try await reply("not json")["id"] == .null)
        #expect(try await reply(#"{"jsonrpc":"2.0","id":4,"method":"resources/list"}"#)["error"]?["code"] == -32601)
        #expect(
            try await reply(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"nope"}}"#)["error"]?["code"]
                == -32602)
        #expect(try await reply(#"{"jsonrpc":"2.0","id":6}"#)["error"]?["code"] == -32600)
    }

    @Test func aBatchIsAnsweredWithOneArray() async throws {
        let reply = try await reply(
            #"[{"jsonrpc":"2.0","id":7,"method":"ping"},{"jsonrpc":"2.0","method":"notifications/initialized"},{"jsonrpc":"2.0","id":8,"method":"ping"}]"#
        )
        #expect(reply.items.compactMap { $0["id"]?.int } == [7, 8])
    }

    @Test func everySearchResultIsListed() throws {
        // The answer, partial or not, lists what was found: a regression test for 1.0.2's first draft.
        let text = DocsTools.searchText(
            query: "menu bar extras", names: ["hig"],
            hits: [IndexEntry(title: "The menu bar", url: "https://developer.apple.com/m", kind: "guideline", parent: "Menus and actions")],
            partial: true, freshness: ["hig (172 pages)"], problems: [])
        #expect(text.contains("has every word"))
        #expect(text.contains("1. The menu bar · guideline · in Menus and actions\n   https://developer.apple.com/m"))
    }

    @Test func toolMistakesComeBackAsToolErrors() async throws {
        let missing = try await reply(
            #"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"search_apple_docs","arguments":{}}}"#)
        #expect(missing["result"]?["isError"] == true)
        let refused = try await reply(
            #"{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"read_apple_doc","arguments":{"url":"https://example.com/documentation/x"}}}"#
        )
        #expect(refused["result"]?["isError"] == true)
        #expect((refused["result"]?["content"]?.items.first?["text"]?.string ?? "").contains("not one of the documentation sources"))
    }
}

/// The plugin manifests and the server report one version.
@Suite struct ManifestTests {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    func manifest(_ name: String) throws -> JSON {
        try JSON(parsing: Data(contentsOf: root.appending(path: ".claude-plugin/\(name)")))
    }

    @Test func versionsAgree() throws {
        #expect(try manifest("plugin.json")["version"]?.string == MCPServer.version)
        #expect(try manifest("marketplace.json")["plugins"]?.items.first?["version"]?.string == MCPServer.version)
    }

    @Test func thePluginStartsTheServerThroughItsLauncher() throws {
        let server = try manifest("plugin.json")["mcpServers"]?["docs"]
        #expect(server?["command"] == "bash")
        #expect(server?["args"] == ["${CLAUDE_PLUGIN_ROOT}/scripts/apple-docs-mcp"])
    }

    @Test func toolNamesFitTheAPILimit() throws {
        // Claude Code calls a plugin's tool mcp__plugin_<plugin>_<server>__<tool>, and tool names can't pass 64 characters.
        let plugin = try manifest("plugin.json")
        let pluginName = try #require(plugin["name"]?.string)
        for server in plugin["mcpServers"]?.object?.keys.sorted() ?? [] {
            for tool in DocsTools.definitions.compactMap({ $0["name"]?.string }) {
                let name = "mcp__plugin_\(pluginName)_\(server)__\(tool)"
                #expect(name.count <= 64, "\(name) is \(name.count) characters")
            }
        }
    }

    @Test func theStandInAnswersWhatTheServerAnswers() throws {
        let file = try JSON(parsing: Data(contentsOf: root.appending(path: "scripts/server-description.json")))
        #expect(
            file == MCPServer.describe(),
            "Regenerate it: swift run apple-docs-mcp --describe > scripts/server-description.json")
    }

    @Test func declaredHostsMatchTheOnesTheServerReads() throws {
        let declared = Set(try manifest("plugin.json")["network"]?["hosts"]?.strings ?? [])
        #expect(declared == AllowedHosts.hosts.union(["raw.githubusercontent.com"]))
    }
}
