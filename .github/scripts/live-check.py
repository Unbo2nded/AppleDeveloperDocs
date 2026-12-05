#!/usr/bin/env python3
"""Uses every tool against the live sites, over MCP, and fails if any answer is wrong or incomplete.

Apple and the Swift project change their pages, JSON and HTML without notice. Each check below asks a tool
something with a known answer and looks for it; every documentation page is read in full, every part, and
must contain no "[unsupported DocC" marker, which the server writes for content it doesn't know how to show.

Usage: live-check.py PATH_TO_SERVER_BINARY
"""

import json
import select
import subprocess
import sys
import time

server = subprocess.Popen([sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
next_id = 0


def request(method, params, seconds=120):
    global next_id
    next_id += 1
    server.stdin.write(json.dumps({"jsonrpc": "2.0", "id": next_id, "method": method, "params": params}) + "\n")
    server.stdin.flush()
    ready, _, _ = select.select([server.stdout], [], [], seconds)
    if not ready:
        raise RuntimeError(f"no reply to {method} within {seconds} s")
    reply = json.loads(server.stdout.readline())
    if reply.get("id") != next_id:
        raise RuntimeError(f"reply for id {reply.get('id')}, expected {next_id}")
    if "error" in reply:
        raise RuntimeError(f"JSON-RPC error: {reply['error']}")
    return reply["result"]


def call(tool, arguments):
    result = request("tools/call", {"name": tool, "arguments": arguments})
    text = "".join(part.get("text", "") for part in result["content"])
    if result.get("isError"):
        raise RuntimeError(f"tool error: {text[:300]}")
    return text


def read_all(url):
    """Every part of a page, joined."""
    parts, page, total = [], 1, 1
    while page <= total:
        text = call("read_apple_doc", {"url": url, "page": page})
        parts.append(text)
        marker = "part 1 of "
        if page == 1 and marker in text.split("\n", 1)[0]:
            total = int(text.split("\n", 1)[0].split(marker, 1)[1].split()[0])
        page += 1
    return "\n".join(parts)


# (what is checked, tool, arguments, text that must appear)
CHECKS = [
    ("search: an AppKit class", "search_apple_docs", {"query": "NSStatusItem", "scopes": ["appkit"]},
     "https://developer.apple.com/documentation/appkit/nsstatusitem"),
    ("search: a member by its parent", "search_apple_docs", {"query": "NSStatusItem button", "scopes": ["appkit"]},
     "nsstatusitem/button"),
    ("search: default scopes", "search_apple_docs", {"query": "MenuBarExtra"},
     "https://developer.apple.com/documentation/swiftui/menubarextra"),
    ("search: the Human Interface Guidelines", "search_apple_docs", {"query": "menu bar", "scopes": ["hig"]},
     "the-menu-bar"),
    ("search: the Swift book", "search_apple_docs", {"query": "Concurrency", "scopes": ["swift-book"]},
     "the-swift-programming-language/concurrency"),
    ("search: the Swift 6 migration guide", "search_apple_docs", {"query": "data race", "scopes": ["swift-migration"]},
     "dataracesafety"),
    ("check: a type by name, newer than the target", "check_apple_api",
     {"symbols": ["NavigationSplitView"], "targets": ["iOS 15.0"]}, "NavigationSplitView — NEEDS AN AVAILABILITY CHECK"),
    ("check: a member by its type", "check_apple_api", {"symbols": ["NSStatusItem.button"], "targets": ["macOS 14.0"]},
     "macOS 14.0: available since 10.10."),
    ("check: overloads of a name", "check_apple_api", {"symbols": ["View.onChange"]}, "onChange(of:perform:) — DEPRECATED"),
    ("check: a path, and a platform the page doesn't list", "check_apple_api",
     {"symbols": ["appkit/nsstatusitem"], "targets": ["iOS 17.0"]}, "NOT AVAILABLE"),
    ("technologies", "list_apple_technologies", {"filter": "swiftui"}, "`swiftui`"),
    ("WWDC list", "list_wwdc_videos", {"event": "wwdc2025", "filter": "liquid glass"}, "Meet Liquid Glass"),
    ("WWDC transcript", "read_wwdc_video", {"video": "wwdc2025/219"}, "## Transcript"),
    ("Swift Evolution list", "swift_evolution", {"query": "sending"}, "SE-0430"),
    ("Swift Evolution proposal", "swift_evolution", {"id": "SE-0430"}, "`sending` parameter and result values"),
]

# (page, text that must appear)
PAGES = [
    ("appkit", "# AppKit"),
    ("appkit/nsstatusitem", "## Declaration"),
    ("swiftui/view", "# View"),
    ("swift/array", "# Array"),
    ("foundation/urlsession", "# URLSession"),
    ("observation/observable()", "Observable"),
    ("xcode-release-notes", "# Xcode Release Notes"),
    ("bundleresources/information-property-list/lsuielement", "- Key: `LSUIElement`"),
    ("https://developer.apple.com/tutorials/swiftui/creating-and-combining-views", "# Creating and combining views"),
    ("https://developer.apple.com/design/human-interface-guidelines/the-menu-bar", "# The menu bar"),
    ("https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency", "# Concurrency"),
    ("https://www.swift.org/migration/documentation/swift-6-concurrency-migration-guide/dataracesafety", "# Data Race Safety"),
    ("https://www.swift.org/documentation/api-design-guidelines/", "Clarity at the point of use"),
    ("https://developer.apple.com/app-store/review/guidelines/", "App Review Guidelines"),
]

failures = []
request("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "live-check", "version": "1"}})
for name, tool, arguments, expected in CHECKS:
    began = time.monotonic()
    try:
        text = call(tool, arguments)
        if expected not in text:
            raise RuntimeError(f"no {expected!r} in the answer: {text[:300]!r}")
        print(f"ok    {name} ({time.monotonic() - began:.1f} s)")
    except Exception as error:  # report every failure, not just the first
        failures.append(name)
        print(f"FAIL  {name}: {error}")
for url, expected in PAGES:
    began = time.monotonic()
    try:
        text = read_all(url)
        if expected not in text:
            raise RuntimeError(f"no {expected!r} on the page")
        if "[unsupported DocC" in text:
            kinds = sorted({line.split("[unsupported DocC", 1)[1].split("]", 1)[0] for line in text.splitlines() if "[unsupported DocC" in line})
            raise RuntimeError(f"content the server can't show:{', '.join(kinds)}")
        print(f"ok    {url} ({time.monotonic() - began:.1f} s)")
    except Exception as error:
        failures.append(url)
        print(f"FAIL  {url}: {error}")

server.stdin.close()
server.wait(timeout=30)
if failures:
    sys.exit(f"{len(failures)} of {len(CHECKS) + len(PAGES)} live checks failed: {', '.join(failures)}")
print(f"All {len(CHECKS) + len(PAGES)} live checks passed.")
