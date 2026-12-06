# The Swift language and Swift Evolution

Swift changes with every release: new syntax, new concurrency rules, new defaults. Whether a piece of code is correct depends on the compiler version and the language settings of the project it is in, so establish those first and look the rule up second.

## Establish the project's Swift

- **Compiler.** `swift --version` on the machine, and `swift-tools-version` on the first line of `Package.swift`.
- **Language mode.** `swiftLanguageModes` (or the older `swiftLanguageVersions`) in `Package.swift`; `SWIFT_VERSION` in an Xcode project. A project can build with a Swift 6 compiler in the Swift 5 language mode, where data-race checks are warnings or off.
- **Concurrency settings.** `SWIFT_STRICT_CONCURRENCY`, `SWIFT_DEFAULT_ACTOR_ISOLATION` and `SWIFT_APPROACHABLE_CONCURRENCY` in Xcode build settings; `swiftSettings` such as `.defaultIsolation(...)` and `.enableUpcomingFeature(...)` in `Package.swift`.

These settings change what the same source means. Code in a module whose default isolation is the main actor is isolated without any annotation; the same code in another module is not. Read the settings before reasoning about isolation, and do not assume a default.

## Where each kind of answer is

| Question | Where |
| --- | --- |
| How a language feature works | The Swift book: `search_apple_docs` with `scopes: ["swift-book"]`, or `read_apple_doc` with `swift-book` for its contents. The concurrency chapter is `https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency`. |
| A data-race or `Sendable` diagnostic, moving to Swift 6 | The migration guide: `scopes: ["swift-migration"]`, or read `https://www.swift.org/migration/documentation/migrationguide` and follow its Topics. |
| Whether a feature exists in a Swift version, and its exact rules | Swift Evolution: `swift_evolution`. |
| A standard library type or function | The API reference: `check_apple_api` or `read_apple_doc` with paths such as `swift/array`. |
| What a Swift release added | `read_apple_doc` with `updates/swift`. |
| Package manifests, targets, plugins, traits | SwiftPM: `scopes: ["swiftpm"]`, or read `https://docs.swift.org/swiftpm/documentation/packagemanagerdocs`. |
| Naming new API | `https://www.swift.org/documentation/api-design-guidelines/` |

Search matches titles. In the Swift book and the migration guide the titles are chapter and section names ("Concurrency", "Data Race Safety"), so when a search finds nothing, read the book's or the guide's contents page and follow its links.

## Check a feature against the project's Swift version

1. Find the proposal: `swift_evolution` with `{"query": "default actor isolation"}` lists matching proposals with their status.
2. Read the status. Only "implemented" with a version number ("implemented, Swift 6.2") says which compilers have the feature: those from that version on. Any other status ("accepted", "activeReview", "returnedForRevision", or "implemented" with no version number) does not say. Treat the feature as absent until the proposal's text or a build shows otherwise.
3. Compare with the project's compiler version. Do not use a feature newer than it.
4. Read the proposal itself with `{"id": "SE-0466"}` when the exact rules matter. Proposals are long; give them to the `apple-developer-docs:docs-researcher` subagent when only one question needs answering.

A feature can also sit behind an upcoming-feature flag until a later language mode. The proposal's text says so, and names the flag.

## Fix a concurrency diagnostic

1. Read the whole diagnostic, including its notes. It names the rule that was broken.
2. Read the project's concurrency settings, listed above.
3. Read the part of the migration guide or the Swift book that covers the rule.
4. Prefer the fix that makes the code safe (isolate the state, make the type `Sendable`, pass a value instead of a reference) over one that hides the diagnostic (`@unchecked Sendable`, `nonisolated(unsafe)`, `@preconcurrency`). Use the second kind only where the guide describes that situation, and say in the reply why it is safe there.
5. For Apple API in the diagnostic, read its declaration with `check_apple_api`: isolation annotations on Apple's types change between SDK releases, and the declaration shows what holds today.
