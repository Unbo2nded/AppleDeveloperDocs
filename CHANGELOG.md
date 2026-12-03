# Changelog

## 1.0.0

The first release.

- Six tools for agents: `search_apple_docs`, `read_apple_doc`, `list_apple_technologies`, `list_wwdc_videos`, `read_wwdc_video` and `swift_evolution`.
- Pages come from developer.apple.com, docs.swift.org, swift.org and the swiftlang/swift-evolution repository, fetched when a tool runs. The server refuses every other host, redirects included.
- Search uses the same indexes developer.apple.com's sidebar is built from. Each search checks with the server whether the stored index changed.
- It installs as the Claude Code plugin `apple-docs@unbo2nded`. The plugin builds the server from source on its first start after an install or update.
