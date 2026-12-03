# Changelog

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
