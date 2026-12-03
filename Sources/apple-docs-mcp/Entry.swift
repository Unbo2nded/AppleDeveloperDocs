import AppleDocsKit
import Foundation

@main
struct AppleDocsMCP {
    static func main() async {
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
