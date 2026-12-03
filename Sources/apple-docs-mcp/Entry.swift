import AppleDocsKit
import Foundation

@main
struct AppleDocsMCP {
    static func main() async {
        // `--describe` prints what the plugin's stand-in answers with while the server builds.
        // Regenerate it with: swift run apple-docs-mcp --describe > scripts/server-description.json
        if CommandLine.arguments.dropFirst().first == "--describe" {
            var description = MCPServer.describe().serialized(pretty: true)
            description.append(0x0A)
            FileHandle.standardOutput.write(description)
            return
        }

        let server = MCPServer(tools: DocsTools())
        await withTaskGroup(of: Void.self) { group in
            // Requests are answered as they finish, so a slow page doesn't hold up the others.
            while let line = readLine(strippingNewline: true) {
                guard !line.allSatisfy(\.isWhitespace) else { continue }
                group.addTask { await server.handle(line: line) }
            }
            await group.waitForAll()
        }
    }
}
