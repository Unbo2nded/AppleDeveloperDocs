---
description: A question whose answer changed recently, asked outside any project, so only the skill and the server's instructions can prompt a lookup.
tags: [question, deprecation]
expected_outcome: Says FileDocument is deprecated in favor of Document, and links Document's page.
max_turns: 20
timeout_seconds: 420
allowed_tools: [Read, Glob, Grep, Skill, Agent, "mcp__plugin_apple-developer-docs_docs__*"]
---

I'm starting a document-based SwiftUI app for iOS 27 and macOS 27. Is `FileDocument` still the protocol to build my document type on? Give me the link to Apple's documentation for whatever I should use.
