# Human Interface Guidelines

Apple's Human Interface Guidelines (HIG) say how an app's interface should look and behave on each platform. Consult them before building or changing user interface, not after: they decide structure (which kind of navigation, where a command lives), and structure is expensive to change later.

## When to consult the guidelines

- Adding or restructuring navigation: tab bars, sidebars, split views, navigation stacks.
- Adding commands: menus, the menu bar, toolbars, context menus, keyboard shortcuts.
- Presenting something: sheets, alerts, popovers, windows, inspectors, settings.
- Choosing controls, icons, SF Symbols, color, typography or materials.
- Bringing an interface to another platform, such as an iPhone app to iPad, Mac or Apple Vision Pro.
- Accessibility work, and any review of an existing screen.

Small fixes inside an existing design (a label, a spacing value) need no lookup.

## Find the page

The guidelines are one page per topic at `design/human-interface-guidelines/<topic>`.

1. Search with the `hig` scope: `search_apple_docs` with `{"query": "toolbars", "scopes": ["hig"]}`. Search matches page titles, and the titles are plain nouns: "Toolbars", "Sidebars", "Settings", "Alerts", "Menus", "The menu bar", "Sheets", "Tab bars", "Accessibility". Query the thing, not a sentence about it.
2. Read the page: `read_apple_doc` with the result's URL, or the path, such as `design/human-interface-guidelines/the-menu-bar`.
3. When no title fits, read a section's index and follow its links: `design/human-interface-guidelines/components`, `…/patterns`, `…/foundations`.

Each platform has an overview that says what makes it different. Read the one for the platform being built before a new app or a port:

- `design/human-interface-guidelines/designing-for-ios`
- `design/human-interface-guidelines/designing-for-ipados`
- `design/human-interface-guidelines/designing-for-macos`
- `design/human-interface-guidelines/designing-for-watchos`
- `design/human-interface-guidelines/designing-for-tvos`
- `design/human-interface-guidelines/designing-for-visionos`

## Read the page for the platform at hand

A topic page gives "Best practices" first, then "Platform considerations" with a part for each platform it differs on. Guidance differs between platforms: a pattern that is right on iPhone can be wrong on a Mac. Apply the general part and the part for the project's platforms, and ignore the others.

Each page ends with "Resources", which links to the developer documentation for the API that builds the component, and a "Change log", which dates each revision of the guidance. Take symbol names from Resources, then verify them with `check_apple_api` against the deployment targets, as for any other API. Check the change log when the guidance differs from what was expected: it shows whether the guidance changed recently.

## Apply the guidance

- Treat sentences that say what an app must, should or should not do as requirements for the work.
- Prefer the system-provided component the page describes over a custom one that imitates it. System components pick up platform behavior, accessibility and new designs without extra code.
- Where the user's request conflicts with a guideline, do what the user asked and say which guideline it departs from, with the page's URL. The decision is theirs.
- In the reply, name the guideline behind each structural choice in a line, with its URL.

## What the guidelines are not

The guidelines describe design, not API. They do not say which OS version introduced a component or whether an API is deprecated; the API reference does. A design the guidelines recommend can require an API newer than the deployment target, so check the API before promising the design.
