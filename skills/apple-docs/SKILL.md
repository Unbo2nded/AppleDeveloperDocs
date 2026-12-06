---
name: apple-docs
description: This skill should be used when writing, changing, reviewing or debugging code for an Apple platform (iOS, iPadOS, macOS, watchOS, tvOS, visionOS) in Swift, SwiftUI, UIKit, AppKit or Objective-C, or editing Xcode project settings, Info.plist keys or entitlements, when the user asks to "build an iOS app", "add a macOS feature", "use the new API", "adopt Liquid Glass", "update for the new SDK", "fix a deprecation warning", "fix a Swift 6 concurrency error", "check availability" or "follow the Human Interface Guidelines", and when the user asks about Apple's API, guidelines or releases, such as "is this API deprecated", "what replaced it", "which iOS version added it", "what's new in SwiftUI", "what does the HIG say" or "will App Review allow this". It says which facts to look up in Apple's live documentation instead of recalling them, how to look them up cheaply, and how to apply availability, deprecation and guideline rules to the code. It is not needed for code that depends on no Apple or Swift API detail.
---

# Working from Apple's documentation

What a model knows about Apple's SDKs is a snapshot from its training. Apple adds API, deprecates API and revises the Human Interface Guidelines every year, so code written from memory regularly uses a type that has since been deprecated, a signature that has changed, or an API newer than the project's deployment target. A model cannot tell which of its memories such a change has made wrong.

The apple-developer-docs tools read developer.apple.com and swift.org at the moment they are called. Treat what they return as the truth, and treat memory as a hint about where to look.

## 1. Decide whether a lookup is required

Look up, and do not recall, when the work depends on any of these:

1. **An Apple API the change adds or alters a call to**, or one under review, unless it was verified earlier in this conversation. Name, argument labels, default values, `async` or `throws`, actor isolation, return type and availability all change between releases.
2. **Anything recent or unfamiliar.** API from the newest OS, Xcode or Swift releases that memory covers, anything the user calls new, latest, current or modern, and any symbol, framework or version number that memory does not recognize. Memory ends at training, so an unfamiliar name or number is probably newer than it, not a mistake: look it up, and do not replace it with a familiar one.
3. **A choice between an older and a newer way** of doing the same thing, and a deprecation warning that the task covers or the change caused.
4. **Exact strings.** Info.plist keys, entitlement keys, capability names, privacy manifest keys.
5. **The structure or conventions of user interface.** Adding or restructuring navigation, menus, toolbars, windows, sheets or settings, choosing controls or icons, accessibility work, or bringing an interface to another platform: the Human Interface Guidelines for the platform at hand. A small fix inside an existing design (a label, a spacing value) needs no lookup.
6. **Swift language rules.** Concurrency diagnostics, macros, and any language feature from a recent Swift release: whether the project's Swift version has it, and under which setting.
7. **App Review, privacy or distribution requirements.**

No lookup is needed for a change that adds or alters no call to Apple API (logic in the project's own types, renames, formatting, refactors), for long-stable Swift standard library and Foundation basics, or for a symbol already verified earlier in this conversation.

When unsure whether an API the change adds is exempt, verify it. One `check_apple_api` call costs less than one wrong build.

## 2. Establish what the project builds for

Before choosing an API, find the two things below. The session's "Apple project" brief gives both when the plugin detected the project. Otherwise search the project files for them; do not read `project.pbxproj` whole.

- **Platforms and deployment targets.** `platforms:` in `Package.swift`, or the `IPHONEOS_DEPLOYMENT_TARGET`, `MACOSX_DEPLOYMENT_TARGET`, `TVOS_DEPLOYMENT_TARGET`, `WATCHOS_DEPLOYMENT_TARGET` and `XROS_DEPLOYMENT_TARGET` build settings in the Xcode project file (`project.pbxproj` or `project.xcproj`) and in `.xcconfig` files.
- **Swift version and concurrency settings**, when the work is on the language or on concurrency. `swift-tools-version`, `swiftLanguageModes`, `SWIFT_VERSION`, `SWIFT_DEFAULT_ACTOR_ISOLATION`, `SWIFT_STRICT_CONCURRENCY`.

The oldest deployment target of each platform decides which API can be called without an availability check. When no target can be found, ask. When the work cannot wait for an answer, do not invent a target: verify without `targets`, read each symbol's `Availability:` line, and say in the reply which OS versions the code needs.

## 3. Look up at the lowest cost

In Claude Code the tools are named `mcp__plugin_apple-developer-docs_docs__<tool>`. If they are not loaded yet, load them by name with tool search. Other agents name the same tools after the `apple-developer-docs` server, so find each one by the last part of its name, such as `check_apple_api`.

The two subagents this manual names come with the Claude Code plugin. In an agent that does not have them, do that step yourself with the same tools.

| Need | Tool |
| --- | --- |
| Verify symbols before using them | `check_apple_api`: the symbols the change relies on, up to 20 in one call, with `targets` set to the deployment targets. A few lines per symbol: declaration, availability, deprecation, verdict. |
| Find a symbol or article | `search_apple_docs`: matches titles, not text. Pass `scopes` with framework ids. |
| Learn how an API works | `read_apple_doc` on the member's or the article's page. |
| Find a framework's id | `list_apple_technologies` with `filter`. |
| What a release changed, WWDC sessions | See `references/releases-and-wwdc.md`. |
| Swift language and Swift Evolution | See `references/swift-language.md`. |

Keep lookups cheap:

- **Verify in batches.** List the symbols the change will use, then check them together, up to 20 in one call: `{"symbols": ["NavigationSplitView", "View.onChange(of:initial:_:)", "NSStatusItem.button"], "targets": ["iOS 17.0", "macOS 14.0"]}`. A member without its argument labels (`View.onChange`) lists its overloads, which shows which one is current.
- **Name the frameworks.** Without `scopes`, `check_apple_api` and `search_apple_docs` look names up in `swift`, `foundation`, `swiftui`, `appkit` and `uikit` (search also looks in the Swift book and in Apple's list of technologies). `scopes` replaces that list of frameworks, so give every framework the call needs, by id: `"scopes": ["swiftui", "storekit"]`. `"hig"`, `"swift-book"`, `"swift-migration"` and `"swiftpm"` are scopes for search only.
- **Read the verdict for what it says.** `NOT FOUND` means the name is not in the scopes that were searched. Correct the scopes or search for the name. If it is still not found, the documentation has no such symbol: say so, and do not present the call as verified. Without `targets`, `OK` means only that the symbol is neither deprecated nor in beta.
- **Read the smallest page that answers the question.** A member's page (`swiftui/view/onchange(of:initial:_:)`) is short. A type's page (`appkit/nswindow`) is long, most of it the list of its members, and can come in more than one part of about 40,000 characters. Read its first part for the overview. To find a member, search for the type's name with a word of the member's (`"NSStatusItem button"`) instead of reading further parts.
- **Guess a type's path, take a member's from a result.** Paths are lowercase `framework/type/member`. A guess works for a framework or a type (`appkit/nswindow`). A member's path carries its argument labels, and sometimes a suffix that tells same-named pages apart, so take it from the `check_apple_api` or search result, which gives each page's URL. When a guess is not found, search for the title, not a question.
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

A result of `NEEDS AN AVAILABILITY CHECK` gives the `if #available(...)` line to write: copy the platform and version from it, and put the older API in the `else`.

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
