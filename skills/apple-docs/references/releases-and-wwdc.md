# What a release changed: updates, release notes and WWDC

Use this when the task is to adopt something new, to update a project for a new SDK, or to answer "what's new in …". The newest releases are the part of Apple's platforms a model knows least, so read first and write second.

## Where the changes are written down

| Source | How to read it | What it holds |
| --- | --- | --- |
| Updates | `read_apple_doc` with `updates` | The latest additions across all documentation, grouped by release. |
| A framework's updates | `updates/swiftui`, `updates/appkit`, `updates/uikit`, `updates/swift`; for others, `search_apple_docs` with `scopes: ["updates"]` | What each release added to one framework, newest first, with links to the new API. |
| Release notes | `ios-ipados-release-notes`, `macos-release-notes`, `watchos-release-notes`, `tvos-release-notes`, `visionos-release-notes`, `xcode-release-notes` | One page per OS or Xcode version: new features, resolved issues, known issues, deprecations. Each of these pages lists its versions; follow the link for the version in question. |
| Technology overviews | `technologyoverviews`, such as `technologyoverviews/liquid-glass` | A guided introduction to a technology that spans frameworks, with links to its adoption guides. |
| Adoption guides | `search_apple_docs` for "Adopting …", "Migrating to …" or "Updating …" | Step-by-step articles for moving existing code to a new API or design. |
| WWDC sessions | `list_wwdc_videos`, `read_wwdc_video` | Why an API exists and how Apple intends it to be used, with the code shown on screen. |

## Adopt a new API or design

1. **Read what changed.** Start with the framework's updates page for the release, then the adoption guide or technology overview if there is one.
2. **Find the session.** `list_wwdc_videos` with `{"event": "wwdc2025", "filter": "liquid glass"}`. Without `event` it lists the latest WWDC only, so pass the year the feature was introduced. `read_wwdc_video` with `{"video": "wwdc2025/219"}` gives the description, chapters, the code shown, chapter summaries and the transcript.
3. **Verify every new symbol.** `check_apple_api` with the symbols and the deployment targets. New API is by definition newer than most deployment targets, so expect `NEEDS AN AVAILABILITY CHECK`.
4. **Write it with availability checks.** Give each new call a fallback for older systems that keeps the feature working there, unless the user wants the feature only on the new OS.
5. **Look for what the release deprecated.** The same updates page and release notes list deprecations. Do not migrate deprecated code the task does not cover; mention it.

Sessions and long articles run to tens of thousands of characters. Give them to the `apple-developer-docs:docs-researcher` subagent with the question to answer, and read only its brief.

## Update a project for a new SDK or Xcode

1. Read the release notes for the Xcode version and for each OS version the project builds against, looking for changes in behavior for apps built with the new SDK.
2. Build, and read every new warning. For each deprecation warning, `check_apple_api` on the symbol gives the replacement.
3. Check the replacements against the deployment targets before using them.
4. Tell the user which changes apply only once the app is rebuilt with the new SDK, and which also affect the shipping build running on the new OS.

## Beta releases

API in a beta SDK is marked "beta" in search results and on its page, and `check_apple_api` reports `BETA`. Beta API can change or disappear before release. Say so when using it, and read the beta's release notes for known issues before relying on it.
