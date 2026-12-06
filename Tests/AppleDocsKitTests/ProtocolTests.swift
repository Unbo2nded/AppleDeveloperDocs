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

    @Test func listsTheSevenToolsWithSchemas() async throws {
        let reply = try await reply(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let tools = reply["result"]?["tools"]?.items ?? []
        #expect(
            tools.compactMap { $0["name"]?.string }.sorted() == [
                "check_apple_api", "list_apple_technologies", "list_wwdc_videos", "read_apple_doc", "read_wwdc_video",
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

/// The plugin manifest and the server report one version.
@Suite struct ManifestTests {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    func manifest(_ name: String) throws -> JSON {
        try JSON(parsing: Data(contentsOf: root.appending(path: ".claude-plugin/\(name)")))
    }

    @Test func versionsAgree() throws {
        #expect(try manifest("plugin.json")["version"]?.string == MCPServer.version)
    }

    @Test func thePluginStartsTheServerThroughItsLauncher() throws {
        let server = try manifest("plugin.json")["mcpServers"]?["docs"]
        #expect(server?["command"] == "bash")
        #expect(server?["args"] == ["${CLAUDE_PLUGIN_ROOT}/scripts/apple-docs-mcp"])
    }

    @Test func theAgentPluginsManifestAgreesWithClaudeCodes() throws {
        // plugin.json at the root describes the same plugin for agents that read the Agent Plugins format.
        let open = try JSON(parsing: Data(contentsOf: root.appending(path: "plugin.json")))
        let claude = try manifest("plugin.json")
        for field in ["name", "version", "author", "homepage", "repository", "license", "keywords"] {
            #expect(open[field] == claude[field], "\(field) differs")
        }
    }

    @Test func theAgentPluginsFormatStartsTheServerThroughItsLauncher() throws {
        // That format takes no placeholder in a command, so mcp.json names the launcher by its path in the
        // plugin, and the agent runs the file itself.
        let servers = try JSON(parsing: Data(contentsOf: root.appending(path: "mcp.json")))["mcpServers"]
        #expect(servers?.object?.keys.sorted() == ["apple-developer-docs"])
        #expect(servers?["apple-developer-docs"]?["type"] == "stdio")
        #expect(servers?["apple-developer-docs"]?["command"] == "./scripts/apple-docs-mcp")
        #expect(FileManager.default.isExecutableFile(atPath: root.appending(path: "scripts/apple-docs-mcp").path))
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

/// The skill, the subagents and the hooks agree with the manifest and the server about names.
@Suite struct ComponentTests {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    func text(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    func files(in folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.appending(path: folder).path).sorted()
            .filter { !$0.hasPrefix(".") }.map { folder + "/" + $0 }
    }

    /// The `key: value` lines between a Markdown file's opening and closing `---`.
    func frontmatter(_ path: String) throws -> [String: String] {
        let lines = try text(path).components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return [:] }
        var fields: [String: String] = [:]
        for line in lines[1..<end] {
            guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" ") else { continue }
            fields[String(line[..<colon])] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return fields
    }

    @Test func theHooksRunThroughTheirLauncher() throws {
        let hooks = try JSON(parsing: Data(contentsOf: root.appending(path: "hooks/hooks.json")))["hooks"]?.object ?? [:]
        #expect(hooks.keys.sorted() == ["PostToolUse", "SessionStart", "SubagentStart"])
        let launcher = "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/run-hook.sh\" "
        var modes: [String] = []
        for groups in hooks.values {
            for hook in groups.items.flatMap({ $0["hooks"]?.items ?? [] }) {
                let command = hook["command"]?.string ?? ""
                #expect(hook["type"] == "command")
                #expect(command.hasPrefix(launcher), "\(command)")
                modes.append(String(command.dropFirst(launcher.count)))
            }
        }
        #expect(modes.sorted() == ["edit-check", "session-brief", "subagent-brief"])
        let script = try text("hooks/apple-project.py")
        for mode in modes { #expect(script.contains("\"\(mode)\""), "the hooks script has no \(mode)") }
        #expect(FileManager.default.isExecutableFile(atPath: root.appending(path: "hooks/run-hook.sh").path))
    }

    @Test func theOptionsAreTheOnesTheHooksRead() throws {
        let manifest = try JSON(parsing: Data(contentsOf: root.appending(path: ".claude-plugin/plugin.json")))
        let options = manifest["userConfig"]?.object ?? [:]
        #expect(options.keys.sorted() == ["edit_check", "session_brief"])
        let script = try text("hooks/apple-project.py")
        for (name, option) in options {
            #expect(option["type"] == "boolean")
            #expect(option["default"] == true)
            #expect(script.contains("option_enabled(\"\(name)\")"), "the hooks script never reads \(name)")
        }
    }

    @Test func everyToolNamedExists() throws {
        // Claude Code calls a plugin's tool mcp__plugin_<plugin>_<server>__<tool>. A tool that is renamed or
        // removed must not leave its old name in a skill, a subagent's tool list or a hook's note.
        let manifest = try JSON(parsing: Data(contentsOf: root.appending(path: ".claude-plugin/plugin.json")))
        let prefix = "mcp__plugin_\(try #require(manifest["name"]?.string))_docs__"
        let tools = Set(DocsTools.definitions.compactMap { $0["name"]?.string })
        let sources =
            try ["hooks/apple-project.py", "skills/apple-docs/SKILL.md"] + files(in: "agents")
            + files(in: "skills/apple-docs/references")
        var named = Set<String>()
        for source in sources {
            var rest = Substring(try text(source))
            while let found = rest.range(of: prefix) {
                rest = rest[found.upperBound...]
                let name = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                if !name.isEmpty { named.insert(String(name)) }
            }
            // Prose names the tools without the prefix.
            for word in try text(source).split(whereSeparator: { !($0.isLetter || $0 == "_") })
            where word.hasSuffix("_apple_api") || word.hasSuffix("_apple_docs") || word.hasSuffix("_apple_doc")
                || word.hasSuffix("_wwdc_videos") || word.hasSuffix("_wwdc_video") || word.hasSuffix("_apple_technologies")
            {
                // A full name splits at the hyphens in the plugin's name; what follows its last "__" is the tool.
                named.insert(String(word).components(separatedBy: "__").last ?? String(word))
            }
        }
        #expect(named.contains("check_apple_api"))
        #expect(named.subtracting(tools).isEmpty, "not tools of the server: \(named.subtracting(tools).sorted())")
        #expect(try text("hooks/apple-project.py").contains("TOOL_PREFIX = \"\(prefix)\""))
    }

    @Test func theSkillAndTheSubagentsAreNamedForTheirFiles() throws {
        let skill = try frontmatter("skills/apple-docs/SKILL.md")
        #expect(skill["name"] == "apple-docs")
        #expect((skill["description"] ?? "").count > 200)
        #expect((skill["description"] ?? "").count <= 1_024)  // the most the Agent Skills format allows
        let agents = try files(in: "agents")
        #expect(agents == ["agents/api-reviewer.md", "agents/docs-researcher.md"])
        for agent in agents {
            let fields = try frontmatter(agent)
            #expect(fields["name"].map { "agents/\($0).md" } == agent)
            #expect((fields["description"] ?? "").hasPrefix("Use this agent when"))
            #expect(fields["tools"] != nil)
        }
        // The skill and the hooks send work to the subagents by these names.
        let manual = try text("skills/apple-docs/SKILL.md")
        #expect(manual.contains("apple-developer-docs:docs-researcher"))
        #expect(manual.contains("apple-developer-docs:api-reviewer"))
        for reference in try files(in: "skills/apple-docs/references") {
            #expect(manual.contains(reference.dropFirst("skills/apple-docs/".count)), "SKILL.md doesn't mention \(reference)")
        }
    }
}
