# Project configuration: Info.plist, entitlements, privacy and App Review

Configuration is made of exact strings. A key that is one character off is ignored without any error, and the feature it was meant to enable fails at run time or in App Review. Never write a key, an entitlement or a build setting name from memory: take it from a page read in this session.

## Information property list keys

A key's page is usually at `bundleresources/information-property-list/<key in lowercase>`, such as `bundleresources/information-property-list/nscamerausagedescription`. When that path is not found, search for the key before concluding that it does not exist. The page gives the exact key, the name Xcode shows for it, its type and the OS versions that read it.

- To find a key, search the `bundleresources` scope: `search_apple_docs` with `{"query": "camera usage", "scopes": ["bundleresources"]}`. The list of all keys is at `bundleresources/information-property-list`.
- Usage description keys (`NS…UsageDescription`) are required when the app uses API that reaches a protected resource such as the camera, the microphone, location or photos. The key's page says so, and links to the article on requesting authorization for that resource.
- A project that generates its Info.plist (`GENERATE_INFOPLIST_FILE = YES`) sets many keys as build settings named `INFOPLIST_KEY_<Key>`, not in a plist file. Look at how the project already sets keys before adding one, and add the new key the same way. A key that has no `INFOPLIST_KEY_` setting goes in an Info.plist file (`INFOPLIST_FILE`), which the build system merges with the values it generates.

## Entitlements

Every entitlement has a page at `bundleresources/entitlements/<key>`, such as `bundleresources/entitlements/com.apple.security.app-sandbox`. The list at `bundleresources/entitlements` is long, so search the `bundleresources` scope for the key or the capability's name instead: `{"query": "com.apple.security.network.client", "scopes": ["bundleresources"]}`.

- The entitlement's page says its type and which platforms honor it.
- Some entitlements also need a capability enabled for the App ID, or Apple's approval. When the entitlement's page says so, tell the user: that step happens in their developer account, and code cannot do it.
- With the App Sandbox on, each kind of access (network client, user-selected files, camera) is a separate entitlement. Add only the ones the feature needs.

## Privacy manifests

`bundleresources/privacy-manifest-files` describes the `PrivacyInfo.xcprivacy` file, which records the types of data an app or third-party SDK collects and the required reasons APIs it uses. Read it, and the pages it links to for those APIs and the reasons that can be declared for each, before adding or changing a manifest. The keys and reasons in a manifest are exact strings too.

## Build settings

`xcode/build-settings-reference` lists Xcode's build settings with their exact names, such as `SWIFT_VERSION`, `SWIFT_STRICT_CONCURRENCY` and `SWIFT_DEFAULT_ACTOR_ISOLATION`. The page runs to several parts, so give a question about a setting to the `apple-developer-docs:docs-researcher` subagent. Other Xcode topics (schemes, signing, build configurations, test plans) are under `xcode`.

Deployment targets are build settings (`IPHONEOS_DEPLOYMENT_TARGET`, `MACOSX_DEPLOYMENT_TARGET`, `TVOS_DEPLOYMENT_TARGET`, `WATCHOS_DEPLOYMENT_TARGET`, `XROS_DEPLOYMENT_TARGET`) or, in a package, the `platforms:` list in `Package.swift`. Do not change one unless the user asks: raising it drops support for every device on an older OS.

## App Review

The App Review Guidelines are at `https://developer.apple.com/app-store/review/guidelines/`, read with `read_apple_doc`. When a feature touches payments, sign-in, user-generated content, private API, background activity, tracking or data collection, read the section that covers it before building, and cite the guideline number in the reply.

The guidelines are policy, and their application is Apple's decision. Report what the guideline says and where the feature stands against it; do not promise that an app will or will not be approved.
