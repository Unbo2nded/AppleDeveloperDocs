# AppleDocsMCP

A local MCP server that gives agents Apple's developer documentation and the Swift project's documentation, read from the source every time a tool runs. Docs change with every OS, Xcode and Swift release, so agents check the current page instead of relying on what they remember.

This project isn't affiliated with Apple. The documentation belongs to Apple and the Swift project. The server fetches it when an agent asks, and stores only the search indexes, in your user cache folder.

## Install in Claude Code

```
/plugin marketplace add Unbo2nded/AppleDocsMCP
/plugin install apple-docs@unbo2nded
```

It needs macOS 14 or later with Swift 6 (Xcode 16 or later). The server runs on your Mac, started by Claude Code for each session; nothing is hosted. The first start after installing or updating builds it from this repository's source, which takes about 10 seconds. The build is kept in the plugin's data folder, so later starts are immediate.

## Sources

The server reads these hosts and refuses every other one, including on redirects:

| Host | What comes from it |
| --- | --- |
| developer.apple.com | API reference, articles, sample code, release notes, technotes, the Human Interface Guidelines, WWDC videos, the App Store Review Guidelines |
| docs.swift.org | The Swift Programming Language, the SwiftPM docs |
| swift.org | The Swift 6 migration guide, the API Design Guidelines and other guides |
| download.swift.org | The Swift Evolution status feed |
| raw.githubusercontent.com, only `swiftlang/swift-evolution` | The text of Swift Evolution proposals |

## Tools

| Tool | What it does |
| --- | --- |
| `search_apple_docs` | Finds symbols, articles and sample code by title in Apple's documentation indexes, plus the Swift book, the migration guide, the SwiftPM docs and the Human Interface Guidelines |
| `read_apple_doc` | Reads a page as Markdown: declaration, availability, discussion, topics, relationships. It takes a URL or a path like `appkit/nsstatusitem` |
| `list_apple_technologies` | Lists Apple's frameworks with the ids that `search_apple_docs` takes as scopes |
| `list_wwdc_videos` | Lists an event's session videos, like `wwdc2025` |
| `read_wwdc_video` | Reads a session's description, chapters, code shown on screen, chapter summaries and full transcript |
| `swift_evolution` | Lists proposals with their status from swift.org, or reads one proposal in full |

Long results come in parts of about 40,000 characters. A tool's `page` argument gets the next part.

## How it stays current

- Pages, transcripts and proposals are fetched live on every call. Nothing is cached.
- Search indexes are 4–5 MB per framework. They are stored in `~/Library/Caches/apple-docs-mcp`, and every search asks the server whether they changed (ETag and Last-Modified). A changed index is downloaded again. If the network is down, the stored copy is used and the result says so.
- Every result starts with its source URL and the time it was fetched.

## Search

Search matches titles (and the parent's title), not full text. It uses the same index files developer.apple.com's sidebar is built from. Apple's site-wide search backend isn't used.

The default scopes are `swift`, `foundation`, `swiftui`, `appkit`, `uikit` and `swift-book`. Set `APPLE_DOCS_SCOPES` to a comma-separated list to change them. Other scopes are any framework id (the last part of `developer.apple.com/documentation/<id>`), `hig`, `swift-migration` and `swiftpm`.

## Other MCP clients

Build the server and run it as a stdio server with no arguments:

```bash
swift build -c release
.build/release/apple-docs-mcp
```

## Tests

```bash
swift test
```

## License

MIT. See [LICENSE](LICENSE).
