---
name: apple-docs
description: This skill should be used when writing, changing, reviewing or debugging code for an Apple platform (iOS, iPadOS, macOS, watchOS, tvOS, visionOS) in Swift, SwiftUI, UIKit, AppKit or Objective-C, or editing Xcode project settings, Info.plist keys or entitlements, and when the user asks to "build an iOS app", "add a macOS feature", "use the new API", "adopt Liquid Glass", "update for the new SDK", "fix a deprecation warning", "fix a Swift 6 concurrency error", "check availability", "follow the Human Interface Guidelines" or "will App Review allow this". It says which facts to look up in Apple's live documentation instead of recalling them, how to look them up cheaply with the apple-developer-docs tools, and how to apply availability, deprecation and guideline rules to the code. It is not needed for code that depends on no Apple or Swift API detail.
---

# Working from Apple's documentation

What a model knows about Apple's SDKs is a snapshot from its training. Apple adds API, deprecates API and revises the Human Interface Guidelines every year, so code written from memory regularly uses a type that has since been deprecated, a signature that has changed, or an API newer than the project's deployment target. For example, in December 2026 the documentation marks SwiftUI's `FileDocument` as deprecated ("Conform your type to Document instead"), which a model trained before that change has no way to know.

The apple-developer-docs tools read developer.apple.com and swift.org at the moment they are called. Treat what they return as the truth, and treat memory as a hint about where to look.

## 1. Establish what the project builds for

Before choosing an API, find:

- **Platforms and deployment targets.** The session's "Apple project" brief gives them when the plugin detected the project. Otherwise read `platforms:` in `Package.swift`, or `IPHONEOS_DEPLOYMENT_TARGET`, `MACOSX_DEPLOYMENT_TARGET`, `TVOS_`, `WATCHOS_` and `XROS_DEPLOYMENT_TARGET` in the Xcode project file (`project.pbxproj` or `project.xcproj`) and in `.xcconfig` files.
- **Swift version and concurrency settings.** `swift-tools-version`, `swiftLanguageModes`, `SWIFT_VERSION`, `SWIFT_DEFAULT_ACTOR_ISOLATION`, `SWIFT_STRICT_CONCURRENCY`.

The oldest deployment target decides which API can be called without an availability check. When no target can be found, ask, or state the assumption in the reply.

## 2. Decide whether a lookup is required

Look up, and do not recall, when the work depends on any of these:

1. **An API not yet verified in this conversation**, where its exact shape matters: name, argument labels, default values, `async` or `throws`, actor isolation, return type.
2. **Anything recent.** API introduced or changed in the last few OS, Xcode or Swift releases, and anything the user calls new, latest, current or modern.
3. **An older way and a newer way** of doing the same thing, and every deprecation warning.
4. **A deployment target older than the newest OS.** Availability then decides whether a call needs a check.
5. **Exact strings.** Info.plist keys, entitlement keys, capability names, privacy manifest keys.
6. **Platform conventions in user interface work.** Navigation, menus, toolbars, windows, sheets, settings, icons, accessibility: the Human Interface Guidelines for the platform at hand.
7. **Swift language rules.** Concurrency diagnostics, macros, syntax that came from a Swift Evolution proposal, whether a feature exists in the project's Swift version.
8. **App Review, privacy or distribution requirements.**

No lookup is needed for logic that uses only long-stable Swift standard library and Foundation basics, for renames, formatting and refactors that leave API calls as they are, for the project's own types, or for a symbol already verified earlier in the same conversation.

When unsure whether memory is current, assume it is not. One `check_apple_api` call costs less than one wrong build.

## 3. Look up at the lowest cost

The tools are named `mcp__plugin_apple-developer-docs_docs__<tool>`. If they are not loaded yet, load them by name with tool search.

| Need | Tool |
| --- | --- |
| Verify symbols before using them | `check_apple_api`: every symbol the change relies on in one call, with `targets` set to the deployment targets. A few lines per symbol: declaration, availability, deprecation, verdict. |
| Find a symbol or article | `search_apple_docs`: matches titles, not text. Pass `scopes` with framework ids. |
| Learn how an API works | `read_apple_doc` on the member's or the article's page. |
| Find a framework's id | `list_apple_technologies` with `filter`. |
| What a release changed, WWDC sessions | See `references/releases-and-wwdc.md`. |
| Swift language and Swift Evolution | See `references/swift-language.md`. |

Keep lookups cheap:

- **Verify in batches.** List the symbols the change will use, then check them together: `{"symbols": ["NavigationSplitView", "View.onChange(of:initial:_:)", "NSStatusItem.button"], "targets": ["iOS 17.0", "macOS 14.0"]}`. A member without its argument labels (`View.onChange`) lists its overloads, which shows which one is current.
- **Read the smallest page that answers the question.** A member's page (`swiftui/view/onchange(of:initial:_:)`) is short. A type's page (`swiftui/view`, `appkit/nswindow`) runs to several parts; read its first part only when the list of members is what is needed.
- **Guess the path, then search.** Paths are lowercase `framework/type/member`. When a guess is not found, search for the title.
- **Search for titles.** Query the symbol or the article title, not a question. Names outside SwiftUI, AppKit, UIKit, Foundation and the standard library need `scopes` (`"storekit"`, `"mapkit"`); `"hig"`, `"swift-book"`, `"swift-migration"` and `"swiftpm"` are scopes too.
- **Run independent lookups in parallel.**
- **Delegate long research.** When a question needs more than about three pages (an unfamiliar framework, a migration, a WWDC session with its code), give it to the `apple-developer-docs:docs-researcher` subagent. It returns a short brief with source links and keeps long pages out of this context.

## 4. Apply what the page says

- **Availability.** Compare the page's `Availability:` line with the deployment targets. Where the API is newer than a target, call it inside `if #available(...)` with a fallback, or mark the enclosing declaration `@available(...)`. Do not raise the deployment target to make code compile unless the user asks for that. A platform the page does not list has no such API: use `#if os(...)` or another API there.
- **Deprecation.** Do not add deprecated API to new code; use the replacement the page names. Where the replacement is newer than the deployment target, use the replacement under an availability check and the older API as its fallback. Existing deprecated calls outside the task stay as they are; mention them in the reply.
- **Beta.** Say that the API is in beta and can still change.
- **Declarations.** Write calls to match today's declaration exactly: labels, defaults, `async`, `throws`, isolation.
- **Disagreement.** Where the page and memory differ, the page wins. Say in a line what differed, so the user can see why the code is not what they might expect.
- **Guidelines.** Treat the Human Interface Guidelines and the App Review Guidelines as requirements for the work. Where the user's request conflicts with one, do what the user asked and tell them about the conflict.
- **Gaps.** When the documentation does not answer the question, or a tool fails, say which part is unverified. Do not present recall as if it had been checked.

A check that reports `NEEDS AN AVAILABILITY CHECK` for `View.glassEffect(_:in:)` against iOS 17.0 and macOS 14.0 leads to code like this:

```swift
if #available(iOS 26.0, macOS 26.0, *) {
    content.glassEffect()
} else {
    content.background(.regularMaterial)
}
```

## 5. Check the result

After adding or changing code that calls Apple API:

- Check any symbol that went into the code without being verified.
- For more than a small change, give the changed files to the `apple-developer-docs:api-reviewer` subagent. It checks each Apple API in them against the live documentation and the deployment targets, and reports what is deprecated, unavailable or declared differently.
- Treat a note from the plugin's edit check ("apple-developer-docs: this edit to … uses API that Apple's documentation index marks deprecated") as a finding from Apple's own index. Confirm it with `check_apple_api`, then fix the code or tell the user why it stays.

## 6. Show the source

For each API decision a reader could question (a replacement for a deprecated API, an availability check, a guideline), give the documentation URL in the reply, one line each. Every tool result gives the URL of each page it read. Do not paste long excerpts.

## Additional resources

Load the reference that matches the work:

- **`references/human-interface-guidelines.md`**: finding and applying the guideline for a piece of user interface.
- **`references/swift-language.md`**: the Swift book, the Swift 6 migration guide, Swift Evolution, and checking a feature against the project's Swift version.
- **`references/releases-and-wwdc.md`**: what a release changed, adopting new API, release notes and WWDC sessions.
- **`references/project-configuration.md`**: Info.plist keys, entitlements, privacy manifests, build settings and App Review.
