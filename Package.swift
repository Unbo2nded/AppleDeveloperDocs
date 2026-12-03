// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AppleDocsMCP",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "apple-docs-mcp", targets: ["apple-docs-mcp"])
    ],
    targets: [
        // Reading Apple's and the Swift project's live documentation, and serving it over MCP.
        .target(name: "AppleDocsKit"),
        // The stdio entry point an agent launches.
        .executableTarget(name: "apple-docs-mcp", dependencies: ["AppleDocsKit"]),
        .testTarget(name: "AppleDocsKitTests", dependencies: ["AppleDocsKit"]),
    ]
)
