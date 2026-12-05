---
max_turns: 20
timeout_seconds: 420
allowed_tools: [Read, Glob, Grep, Skill, Agent, Write, Edit, "mcp__plugin_apple-developer-docs_docs__*"]
---

Add a `truncate(text: string, max: number)` function in src/text.ts. It should cut the text at a word boundary so the result is at most `max` characters, and end it with an ellipsis when it cut anything.
