# Changelog

## 2.1.0

Other agents can install the plugin, and it comes from a marketplace of its own.

- A `plugin.json` and an `mcp.json` at the root describe the plugin in the [Agent Plugins](https://agent-plugins.org) format, so agents that read it get the skill and the tools: GitHub Copilot CLI, VS Code, Codex and OpenClaw among them. The hooks and the subagents remain Claude Code plugin parts. The README has each agent's install command and says what has been run.
- The launcher builds in the data folder that such an agent gives as `PLUGIN_DATA`, as it does in the one Claude Code gives.
- The skill's description is 1,020 characters, down from 1,067, because the Agent Skills format allows 1,024. The skill also says how the tools are named outside Claude Code, and what to do in an agent that doesn't have the subagents.
- The marketplace is now [Unbo2nded/Plugins](https://github.com/Unbo2nded/Plugins). This repository carries a copy of its files, so `/plugin marketplace add Unbo2nded/AppleDeveloperDocs` adds the same marketplace.

## 2.0.0

The plugin now tells agents when to consult the documentation and what to do with it. Until now it only gave them the tools, and left it to the agent to think of using them.

- In an Apple project, each session and each subagent starts with a brief: the project's platforms, deployment targets, Swift version and settings and the Apple frameworks it imports, then when to look something up and with which tool. A folder is an Apple project when it has a `Package.swift`, an Xcode project or workspace, a Tuist `Project.swift` or an XcodeGen `project.yml`, at its root or, in a git repository, up to two folders down. Other folders get no brief.
- After an edit to a Swift or Objective-C file, a check names API in the new code that Apple's documentation index marks deprecated, with its documentation link. It runs wherever the file is, reads the indexes the server has already stored, reports only what the edit added, and never blocks an edit.
- A new tool, `check_apple_api`, checks up to 20 symbols in one call: declaration, availability and deprecation for each, and against the deployment targets you pass, whether each needs an availability check or can't be used. It takes names such as `NSStatusItem.button` as well as paths.
- The `apple-docs` skill says which facts to look up instead of recalling, how to look them up cheaply, and how to apply availability, deprecation and the guidelines. It has reference files for the Human Interface Guidelines, the Swift language and Swift Evolution, releases and WWDC, and project configuration.
- Two subagents: `docs-researcher` reads as many pages as a question needs and returns a short brief with source links, and `api-reviewer` checks changed code against the live documentation and the deployment targets.
- Two options, `session_brief` and `edit_check`, turn the brief and the check off.
- The server's instructions now say when a lookup is needed, for clients that have only the tools.
- An eval suite for `claude plugin eval` runs six cases with and without the plugin.

The six tools of 1.x are unchanged. It is a major version because the plugin now adds a brief to sessions in Apple projects.

## 1.1.0

- The project is now AppleDeveloperDocs, and the plugin is now `apple-developer-docs@unbo2nded`; its MCP server is `docs`. To move from 1.0.x, uninstall `apple-docs@unbo2nded`, then add the marketplace from `Unbo2nded/AppleDeveloperDocs` and install `apple-developer-docs@unbo2nded`. The tools are unchanged.
- The plugin and the README say it's unofficial, and the README has example prompts.
- CI also runs on Xcode 27. A weekly live check uses every tool against Apple's and swift.org's sites, so a change on their side that breaks a tool shows up.

## 1.0.2

- Searches and filters match Apple's typographic quotes and dashes, so "What's new in Swift" finds "What’s new in Swift".
- When no title has every word of a query of three or more words, search lists the titles with the most of them, and says so. Common words like "in" and "the" don't count.
- When two first starts overlap, the build log keeps both builds' output.

## 1.0.1

- Claude Code connects right away on the first start after an install or update, even on Macs where building the server takes longer than the 30 seconds it waits. A stand-in answers until the build finishes, then hands over to the server, and tool calls made meanwhile wait for the build.
- The build finishes even if Claude Code stops the server, so the next start is immediate.
- If the build fails, tool calls say why, and the build log is kept in the plugin's data folder.

## 1.0.0

The first release.

- Six tools for agents: `search_apple_docs`, `read_apple_doc`, `list_apple_technologies`, `list_wwdc_videos`, `read_wwdc_video` and `swift_evolution`.
- Pages come from developer.apple.com, docs.swift.org, swift.org and the swiftlang/swift-evolution repository, fetched when a tool runs. The server refuses every other host, redirects included.
- Search uses the same indexes developer.apple.com's sidebar is built from. Each search checks with the server whether the stored index changed.
- It installs as the Claude Code plugin `apple-docs@unbo2nded`. The plugin builds the server from source on its first start after an install or update.
