# AppleDeveloperDocs

[![CI](https://github.com/Unbo2nded/AppleDeveloperDocs/actions/workflows/ci.yml/badge.svg)](https://github.com/Unbo2nded/AppleDeveloperDocs/actions/workflows/ci.yml) [![Live check](https://github.com/Unbo2nded/AppleDeveloperDocs/actions/workflows/live-check.yml/badge.svg)](https://github.com/Unbo2nded/AppleDeveloperDocs/actions/workflows/live-check.yml)

Unofficial. An MCP server, packaged as a Claude Code plugin, that gives agents Apple's developer documentation and the Swift project's documentation, read from the source every time a tool runs. Docs change with every OS, Xcode and Swift release, so agents check the current page instead of relying on what they remember.

This project isn't affiliated with or endorsed by Apple. The documentation belongs to Apple and the Swift project. The server fetches it when an agent asks, and stores only the search indexes, in your user cache folder.

## Install in Claude Code

```
/plugin marketplace add Unbo2nded/AppleDeveloperDocs
/plugin install apple-developer-docs@unbo2nded
```

The tools appear in your next session. If you installed it as `apple-docs` (versions 1.0.x), remove that first with `/plugin uninstall apple-docs@unbo2nded`.

## Example prompts

- "Before you change our menu bar code, check `NSStatusItem` in Apple's docs: what's its current API, and what's new in macOS 27?"
- "Search the Human Interface Guidelines for the menu bar and summarize what Apple says a menu bar extra should do."
- "Find the WWDC25 session on Liquid Glass and tell me what it says about when to use the Clear variant."

**Requirements:** macOS 14 or later, with Xcode 16 or later or the Command Line Tools (Swift 6). There's no account or key.

The server runs on your Mac; Claude Code starts it for each session, and nothing is hosted. The first start after installing or updating builds the server from this repository's source: about 10 seconds on an Apple silicon Mac, longer on slower ones. Claude Code connects right away, and a tool call made during the build waits for it. The build is kept in the plugin's data folder, so later starts are immediate.

## Tools

| Tool | What it does | Example |
| --- | --- | --- |
| `search_apple_docs` | Finds symbols, articles and sample code by title in Apple's documentation indexes, plus the Swift book, the Swift 6 migration guide, the SwiftPM docs and the Human Interface Guidelines | `{"query": "NSStatusItem button", "scopes": ["appkit"]}` |
| `read_apple_doc` | Reads a page as Markdown: declaration, availability, discussion, topics and relationships. It takes a URL or a path | `{"url": "appkit/nsstatusitem"}` |
| `list_apple_technologies` | Lists Apple's frameworks with the ids `search_apple_docs` takes as scopes | `{"filter": "quartz"}` |
| `list_wwdc_videos` | Lists an event's session videos | `{"event": "wwdc2025", "filter": "swiftui"}` |
| `read_wwdc_video` | Reads a session's description, chapters, the code shown on screen, chapter summaries and the full transcript | `{"video": "wwdc2025/219"}` |
| `swift_evolution` | Lists proposals with their status from swift.org, or reads one in full | `{"id": "SE-0430"}` |

`read_apple_doc` reads API reference, articles, sample code, release notes, technotes, tutorials, Info.plist keys, the Human Interface Guidelines, the Swift book, swift.org's guides and other developer.apple.com pages such as the App Store Review Guidelines.

Long results come in parts of about 40,000 characters. Pass `page` to get the next part.

## Where it reads from

The server reads these hosts and refuses every other one, including on redirects. It sends them only the address of the page it wants, with the user agent `apple-docs-mcp/1.0`.

| Host | What comes from it |
| --- | --- |
| developer.apple.com | API reference, articles, sample code, release notes, technotes, the Human Interface Guidelines, WWDC videos, the App Store Review Guidelines |
| docs.swift.org | The Swift Programming Language and the SwiftPM docs |
| swift.org, www.swift.org | The Swift 6 migration guide, the API Design Guidelines and other guides |
| download.swift.org | The Swift Evolution status feed |
| raw.githubusercontent.com, only `swiftlang/swift-evolution` | The text of Swift Evolution proposals |

## How it stays current

- Pages, transcripts and proposals are fetched live on every call. Nothing is cached.
- Search indexes are 1–7 MB per framework. They are stored in `~/Library/Caches/apple-docs-mcp`, and every search asks the server whether they changed (ETag and Last-Modified). A changed index is downloaded again. If the network is down, the stored copy is used and the result says so.
- Every result starts with its source URL and the time it was fetched.

## Search

Search matches titles (and the parent's title), not full text. It uses the same index files developer.apple.com's sidebar is built from. Apple's site-wide search isn't used. When no title has every word of a longer query, it lists the titles with the most of them, and says so. Typographic quotes and dashes match plain ones.

The default scopes are `swift`, `foundation`, `swiftui`, `appkit`, `uikit` and `swift-book`. Set `APPLE_DOCS_SCOPES` to a comma-separated list to change them. Other scopes are any framework id (the last part of `developer.apple.com/documentation/<id>`), `hig`, `swift-migration` and `swiftpm`. The first search downloads the default indexes, about 22 MB.

## Other MCP clients

Build the server, then configure your client to run it as a stdio server with no arguments:

```bash
git clone https://github.com/Unbo2nded/AppleDeveloperDocs.git
cd AppleDeveloperDocs
swift build -c release
```

```json
{
  "mcpServers": {
    "apple-developer-docs": {
      "command": "/path/to/AppleDeveloperDocs/.build/release/apple-docs-mcp"
    }
  }
}
```

## Troubleshooting

- **The first tool call takes a while.** It waits for the build that follows an install or update. If the build fails, tool calls say why; the log is at `~/.claude/plugins/data/apple-developer-docs-unbo2nded/build/build.log`.
- **"building the server needs Xcode 16 or later".** Install Xcode, or the Command Line Tools with `xcode-select --install`.
- **Stale or broken search results.** Delete `~/Library/Caches/apple-docs-mcp`. The indexes download again on the next search.

## Development

```bash
swift build
swift test
python3 .github/scripts/first-start.py
```

- `Sources/AppleDocsKit`: fetching, rendering, search and the MCP protocol.
- `Sources/apple-docs-mcp`: the stdio entry point.
- `scripts/apple-docs-mcp`: the plugin's launcher. It runs the server, or, when the server needs building, `scripts/serve-while-building.py`.
- `scripts/serve-while-building.py`: builds the server and answers Claude Code meanwhile from `scripts/server-description.json`, then hands over to the server. A test keeps that file identical to what the server says; after changing a tool, regenerate it with `swift run apple-docs-mcp --describe > scripts/server-description.json`.
- `.claude-plugin`: the plugin and marketplace manifests. Keep their versions in step with `MCPServer.version`; a test checks this.

CI runs the tests, and checks first starts through the launcher, including one the client gives up on, on every push and pull request, on Xcode 16, 26 and 27. Neither touches the network.

A live check runs every Monday and on demand: `.github/scripts/live-check.py` uses every tool against Apple's and swift.org's sites, so a change on their side that breaks a tool turns the badge red.

## License

MIT. See [LICENSE](LICENSE).
