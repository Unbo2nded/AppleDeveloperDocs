# AppleDeveloperDocs

[![CI](https://github.com/Unbo2nded/AppleDeveloperDocs/actions/workflows/ci.yml/badge.svg)](https://github.com/Unbo2nded/AppleDeveloperDocs/actions/workflows/ci.yml) [![Live check](https://github.com/Unbo2nded/AppleDeveloperDocs/actions/workflows/live-check.yml/badge.svg)](https://github.com/Unbo2nded/AppleDeveloperDocs/actions/workflows/live-check.yml)

Unofficial. A Claude Code plugin that makes agents read and follow Apple's developer documentation when they work on code for an Apple platform. Its MCP server reads Apple's and the Swift project's documentation from the source every time a tool runs. Its skill, hooks and subagents tell the agent when to look something up and what to do with what it finds, and stay out of projects that have nothing to do with Apple.

Docs change with every OS, Xcode and Swift release, and an agent's memory of them stops at its training. So code written from memory keeps using API that has since been deprecated, or API newer than the project's deployment target. This plugin has the agent check the current page instead.

This project isn't affiliated with or endorsed by Apple. The documentation belongs to Apple and the Swift project. The server fetches it when an agent asks, and stores only the search indexes, in your user cache folder.

## Install in Claude Code

```
/plugin marketplace add Unbo2nded/Plugins
/plugin install apple-developer-docs@unbo2nded
```

Everything is active from your next session. [Unbo2nded/Plugins](https://github.com/Unbo2nded/Plugins) is the marketplace of Unbo2nded's plugins. This repository carries a copy of it, so `/plugin marketplace add Unbo2nded/AppleDeveloperDocs` adds the same marketplace. If you installed the plugin as `apple-docs` (versions 1.0.x), remove that first with `/plugin uninstall apple-docs@unbo2nded`.

**Requirements:** macOS 14 or later, with Xcode 16 or later or the Command Line Tools (Swift 6). There's no account or key.

The server runs on your Mac; Claude Code starts it for each session, and nothing is hosted. The first start after installing or updating builds the server from this repository's source: about 10 seconds on an Apple silicon Mac, longer on slower ones. Claude Code connects right away, and a tool call made during the build waits for it. The build is kept in the plugin's data folder, so later starts are immediate.

## Install in other agents

Other agents get the skill and the tools. The hooks and the subagents are Claude Code plugin parts: an agent has them only if it runs Claude Code's plugin format itself. The requirements are the same, because the plugin builds its server on your Mac.

| Agent | Install |
| --- | --- |
| GitHub Copilot CLI | `copilot plugin marketplace add Unbo2nded/Plugins`, then `copilot plugin install apple-developer-docs@unbo2nded` |
| VS Code | Run **Chat: Install Plugin from Source** from the Command Palette, and enter `https://github.com/Unbo2nded/AppleDeveloperDocs` |
| Codex CLI | `codex plugin marketplace add Unbo2nded/Plugins`, then install it from `/plugins` |
| CodeBuddy | `/plugin marketplace add Unbo2nded/Plugins`, then `/plugin install apple-developer-docs@unbo2nded` |
| Devin CLI | `devin plugins install Unbo2nded/AppleDeveloperDocs` |
| OpenClaw | `openclaw plugins install git:github.com/Unbo2nded/AppleDeveloperDocs` |

- **Grok Build**'s terminal UI reads the plugins that Claude Code has on the same Mac, so after the Claude Code install there is nothing more to run.
- **Any other agent that reads Agent Skills** takes the skill from `npx skills add Unbo2nded/AppleDeveloperDocs`. The skill needs the tools, so also set the server up as [Other MCP clients](#other-mcp-clients) says.
- **Gemini CLI, Antigravity and Goose** can't take this repository as a plugin or an extension. Each looks for its own hooks or subagents in the folders that hold Claude Code's, and would misread them. Use the skill installer and the server setup there too.
- **Codex** looks for hooks in the same `hooks` folder that holds Claude Code's, and asks you to review them before it runs them. They are written for Claude Code: the brief they add names the tools by Claude Code's names, and the edit check watches for Claude Code's edit tools. The skill and the tools don't need them.
- Droid, Augment and Qwen Code read Claude Code plugins, but their documentation doesn't say whether they start a server that the plugin's manifest declares, so they aren't in the table.

Only the Claude Code install has been run. The other commands follow each agent's own documentation. This repository's first-start check starts the server the way the [Agent Plugins](https://agent-plugins.org) format describes, which is the format GitHub Copilot CLI, VS Code, Codex and OpenClaw read.

## What it does in a session

| Part | When it acts | What it does |
| --- | --- | --- |
| Project brief (hook) | At the start of a session and of each subagent, in an Apple project only | Tells the agent what the project builds for: platforms, deployment targets, Swift version and settings, the Apple frameworks its sources import. Then says when to consult the documentation, and with which tool. |
| Deprecated API check (hook) | After an edit to a Swift or Objective-C file | Names API in the new code that Apple's documentation index marks deprecated, with its documentation link. |
| `apple-docs` skill | When the agent works on Apple-platform code, in any folder | Says which facts to look up instead of recalling, how to look them up cheaply, and how to apply availability, deprecation and guidelines to the code. |
| `docs-researcher` subagent | When a question needs more than a few pages of reading | Reads the pages and returns a short brief with source links, so long pages stay out of the main conversation. |
| `api-reviewer` subagent | After the agent changes code that calls Apple API, or when you ask | Checks the changed code against the live documentation and the deployment targets, and reports what is deprecated, unavailable or declared differently. It edits nothing. |
| Tools (MCP server) | Whenever the agent calls them | Read the documentation live. See [Tools](#tools). |

### Which projects count

A folder is an Apple project when it holds a `Package.swift`, an `.xcodeproj` or `.xcworkspace`, a Tuist `Project.swift`, or an XcodeGen `project.yml` or `project.yaml`. Other tools use those last three names too, so their content decides: a Tuist manifest imports `ProjectDescription`, and an XcodeGen spec has targets for an Apple platform. In a git repository that has none of these at its root, the plugin also looks up to two folders down, so an app inside a larger repository is found; folders of dependencies and build products are skipped. Everywhere else there is no brief.

Deployment targets come from `platforms:` in `Package.swift`, and from the `…_DEPLOYMENT_TARGET` build settings in `project.pbxproj`, `project.xcproj` and `.xcconfig` files. When targets differ within a project, the brief gives the lowest for each platform, since that one decides which API needs an availability check.

### The deprecated API check

The check runs for a Swift or Objective-C file wherever it is, not only in a folder that counts as an Apple project. It compares what an edit added with the indexes the server has stored for the frameworks the file imports, so it works for a framework once a search or a check has loaded that framework's index. It reads those indexes and keeps a digest of each in the plugin's data folder; it uses no network and no model. It reports:

- a type, when every page with that name in the framework is deprecated, such as `NavigationView`;
- a SwiftUI modifier, when every page with that name is deprecated, the name has more than one word, and no imported framework has a current method of the same name, such as `foregroundColor(_:)`.

It matches by name, so it leaves out a name the project declares itself, and it never blocks or changes an edit: its note asks the agent to confirm with `check_apple_api` and then to use the replacement or say why not.

### Options

Both hooks are on by default. Each has an option that turns it off:

| Option | Turns off |
| --- | --- |
| `session_brief` | The project brief, for sessions and subagents |
| `edit_check` | The deprecated API check |

`claude plugin configure apple-developer-docs@unbo2nded` shows the options and their values. In a settings file they are:

```json
{
  "pluginConfigs": {
    "apple-developer-docs@unbo2nded": { "options": { "session_brief": true, "edit_check": false } }
  }
}
```

### What it costs

The skill's and the two subagents' descriptions are in every session, about 950 tokens by `claude plugin details`. The brief is added only in an Apple project. It is about 1,200 characters for a project with one manifest, and longer when a repository holds several. The skill's text (about 3,600 tokens) loads when the agent uses it.

## Example prompts

In an Apple project the agent consults the documentation without being asked. You can also ask:

- "Before you change our menu bar code, check `NSStatusItem` in Apple's docs: what's its current API, and what's new in macOS 27?"
- "Search the Human Interface Guidelines for the menu bar and summarize what Apple says a menu bar extra should do."
- "Find the WWDC25 session on Liquid Glass and tell me what it says about when to use the Clear variant."
- "Use the api-reviewer on what you just changed."

## Tools

| Tool | What it does | Example |
| --- | --- | --- |
| `check_apple_api` | Checks up to 20 symbols in one call: each one's declaration, availability and deprecation, and, given the deployment targets, whether it needs an availability check or can't be used. Much shorter than reading each page | `{"symbols": ["NavigationStack", "NSStatusItem.button"], "targets": ["iOS 17.0", "macOS 14.0"]}` |
| `search_apple_docs` | Finds symbols, articles and sample code by title in Apple's documentation indexes, plus the Swift book, the Swift 6 migration guide, the SwiftPM docs and the Human Interface Guidelines | `{"query": "NSStatusItem button", "scopes": ["appkit"]}` |
| `read_apple_doc` | Reads a page as Markdown: declaration, availability, discussion, topics and relationships. It takes a URL or a path | `{"url": "appkit/nsstatusitem"}` |
| `list_apple_technologies` | Lists Apple's frameworks with the ids `search_apple_docs` takes as scopes | `{"filter": "quartz"}` |
| `list_wwdc_videos` | Lists an event's session videos | `{"event": "wwdc2025", "filter": "swiftui"}` |
| `read_wwdc_video` | Reads a session's description, chapters, the code shown on screen, chapter summaries and the full transcript | `{"video": "wwdc2025/219"}` |
| `swift_evolution` | Lists proposals with their status from swift.org, or reads one in full | `{"id": "SE-0430"}` |

`check_apple_api` takes names (`"NavigationStack"`, `"NSStatusItem.button"`, `"View.onChange(of:initial:_:)"`) or documentation paths. A member given without its argument labels lists its overloads. Each page gets a verdict: `OK`, or one or more of `DEPRECATED`, `NEEDS AN AVAILABILITY CHECK`, `NOT AVAILABLE` and `BETA`. A page that isn't a symbol's gets `NO AVAILABILITY INFORMATION`, and a name no page has gets `NOT FOUND`. A name that several pages share is answered with up to four of them. Names are looked up in `swift`, `foundation`, `swiftui`, `appkit` and `uikit` unless `scopes` names other frameworks.

`read_apple_doc` reads API reference, articles, sample code, release notes, technotes, tutorials, Info.plist keys, the Human Interface Guidelines, the Swift book, swift.org's guides and other developer.apple.com pages such as the App Store Review Guidelines.

Long results come in parts of about 40,000 characters. Pass `page` to get the next part.

## Where it reads from

The server reads these hosts and refuses every other one, including on redirects. It sends them only the address of the page it wants, with the user agent `apple-docs-mcp/1.0`. The hooks read files in the project and in the server's cache folder, keep a digest of each index in the plugin's data folder, and reach no host.

| Host | What comes from it |
| --- | --- |
| developer.apple.com | API reference, articles, sample code, release notes, technotes, the Human Interface Guidelines, WWDC videos, the App Store Review Guidelines |
| docs.swift.org | The Swift Programming Language and the SwiftPM docs |
| swift.org, www.swift.org | The Swift 6 migration guide, the API Design Guidelines and other guides |
| download.swift.org | The Swift Evolution status feed |
| raw.githubusercontent.com, only `swiftlang/swift-evolution` | The text of Swift Evolution proposals |

## How it stays current

- Pages, transcripts and proposals are fetched live on every call. Nothing is cached.
- Search indexes are 1–7 MB per framework. They are stored in `~/Library/Caches/apple-docs-mcp`, and every search or check asks the server whether they changed (ETag and Last-Modified). A changed index is downloaded again. If the network is down, the stored copy is used and the result says so.
- Every result starts with its source URL and the time it was fetched.
- The deprecated API check reads the stored indexes as they are, and its note says when Apple last changed them.

## Search

Search matches titles (and the parent's title), not full text. It uses the same index files developer.apple.com's sidebar is built from. Apple's site-wide search isn't used. When no title has every word of a longer query, it lists the titles with the most of them, and says so. Typographic quotes and dashes match plain ones.

The default scopes are `swift`, `foundation`, `swiftui`, `appkit`, `uikit` and `swift-book`. Set `APPLE_DOCS_SCOPES` to a comma-separated list to change them. Other scopes are any framework id (the last part of `developer.apple.com/documentation/<id>`), `hig`, `swift-migration` and `swiftpm`. The first search downloads the default indexes, about 22 MB.

## Other MCP clients

Any client that speaks MCP can run the server without the plugin. It gets the tools, and the server's instructions, which say when a lookup is needed. Build the server, then configure your client to run it as a stdio server with no arguments:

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
- **No brief in an Apple project.** See [Which projects count](#which-projects-count), and check that `session_brief` is on. To see why a hook stayed silent, run it by hand: `echo '{"cwd": "/path/to/project"}' | APPLE_DOCS_HOOK_DEBUG=1 bash hooks/run-hook.sh session-brief` from the plugin's folder.
- **The deprecated API check says nothing.** It only knows frameworks whose index the server has stored, and only what an edit added. A search or a check in the framework stores its index.
- **The check names something that isn't Apple's.** It matches by name. Tell the agent, or turn `edit_check` off.

## Development

```bash
swift build
swift test
python3 Tests/HookTests/test_hooks.py
python3 .github/scripts/first-start.py
claude plugin validate . --strict
```

- `Sources/AppleDocsKit`: fetching, rendering, search, checking symbols and the MCP protocol.
- `Sources/apple-docs-mcp`: the stdio entry point.
- `scripts/apple-docs-mcp`: the plugin's launcher. It runs the server, or, when the server needs building, `scripts/serve-while-building.py`.
- `scripts/serve-while-building.py`: builds the server and answers Claude Code meanwhile from `scripts/server-description.json`, then hands over to the server. A test keeps that file identical to what the server says; after changing a tool, regenerate it with `swift run apple-docs-mcp --describe > scripts/server-description.json`.
- `hooks/hooks.json`, `hooks/run-hook.sh`, `hooks/apple-project.py`: the hooks. The launcher runs the Python script, which finds the project and writes the brief, and checks edits. Its tests build their own projects and indexes in temporary folders.
- `skills/apple-docs`: the skill and its reference files. `agents`: the two subagents.
- `evals`: cases for `claude plugin eval`, which runs each with and without the plugin.
- `plugin.json` and `mcp.json`: the same plugin for agents that read the [Agent Plugins](https://agent-plugins.org) format, which covers the skill and the server. Tests keep the manifest in step with Claude Code's, and the first-start check starts the server through `mcp.json`.
- `.claude-plugin/plugin.json`: the plugin manifest. Keep its version in step with `MCPServer.version`; a test checks this. Tests also check that every tool the skill, the subagents and the hooks name exists, and that the plugin's options are the ones the hooks read.
- `.claude-plugin/marketplace.json`, `.github/plugin/marketplace.json`, `.agents/plugins/marketplace.json` and `.codebuddy-plugin/marketplace.json`: copies of the marketplace files in [Unbo2nded/Plugins](https://github.com/Unbo2nded/Plugins). They are written there, and `.github/workflows/sync-marketplace.yml` fetches them again every day, so don't edit them. To fetch them now, run `gh workflow run sync-marketplace.yml`. Their entries carry no version.

CI runs the Swift and hook tests, and checks first starts through the launcher, including one the client gives up on, on every push and pull request, on Xcode 16, 26 and 27. None of it touches the network.

A live check runs every Monday and on demand: `.github/scripts/live-check.py` uses every tool against Apple's and swift.org's sites, so a change on their side that breaks a tool turns the badge red.

The evals run real agent sessions on your account and read the live documentation, so they aren't part of CI. Four cases expect a lookup and two expect none:

```bash
claude plugin eval . --scaffold --allow-real-servers --allow-tools Write Edit "mcp__plugin_apple-developer-docs_docs__*"
```

## License

MIT. See [LICENSE](LICENSE).
