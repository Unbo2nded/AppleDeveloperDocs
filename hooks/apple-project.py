#!/usr/bin/env python3
"""The plugin's hooks: what Claude Code runs at the start of a session or subagent, and after an edit.

    apple-project.py session-brief    SessionStart: in an Apple project, says what the project builds for
                                      and when to consult the live documentation.
    apple-project.py subagent-brief   SubagentStart: the same, shorter, for a subagent.
    apple-project.py edit-check       PostToolUse on Edit and Write: names API in the new code that Apple's
                                      documentation index marks deprecated.

Each reads the hook's JSON from stdin and, when it has something to say, prints the JSON that adds a note to
the model's context. In a project that isn't an Apple one, and on any problem, it prints nothing and exits 0:
a hook must never get in a session's way. Nothing here reaches the network; the edit check reads the index
files the documentation server already keeps in ~/Library/Caches/apple-docs-mcp.

Set APPLE_DOCS_HOOK_DEBUG=1 to see why a hook stayed silent. Runs on the Python 3.9 that comes with Xcode.
"""

import json
import os
import re
import sys
import time
import unicodedata

TOOL_PREFIX = "mcp__plugin_apple-developer-docs_docs__"
SITE = "https://developer.apple.com"

# Folders that hold dependencies and build products, not the project's own sources.
SKIPPED_DIRECTORIES = {
    "node_modules", "Pods", "Carthage", "DerivedData", "build", "Build", "dist", "vendor", "SourcePackages",
    "checkouts", "target", "venv", "__pycache__", "xcuserdata",
}


def debug(message):
    if os.environ.get("APPLE_DOCS_HOOK_DEBUG"):
        sys.stderr.write("apple-developer-docs hook: " + message + "\n")


def option_enabled(name):
    """A plugin option, which Claude Code passes as CLAUDE_PLUGIN_OPTION_<NAME> once the user has set it."""
    value = os.environ.get("CLAUDE_PLUGIN_OPTION_" + name.upper())
    return value is None or value.strip().lower() not in ("false", "0", "no", "off")


def read_text(path, limit):
    try:
        with open(path, "rb") as file:
            return file.read(limit).decode("utf-8", "replace")
    except OSError:
        return ""


def plain(name, limit=120):
    """A file or folder name made fit to quote in a note: one line, no control characters, not too long.
    A name is whatever a repository's author chose, and it must not be able to pass for the note's own text."""
    kept = "".join(" " if unicodedata.category(character) in ("Cc", "Cf", "Cs", "Co", "Cn", "Zl", "Zp") else character
                   for character in name)
    kept = " ".join(kept.split())
    return kept if len(kept) <= limit else kept[:limit - 1] + "…"


def version_key(version):
    return [int(part) for part in version.split(".")]


def short_version(version):
    return version if "." in version else version + ".0"


# ---------------------------------------------------------------------------------------------------------
# Finding the project and what it builds for

SETTING_PLATFORMS = {"IPHONEOS": "iOS", "MACOSX": "macOS", "TVOS": "tvOS", "WATCHOS": "watchOS", "XROS": "visionOS"}
PACKAGE_PLATFORMS = {"iOS": "iOS", "macOS": "macOS", "tvOS": "tvOS", "watchOS": "watchOS", "visionOS": "visionOS",
                     "macCatalyst": "Mac Catalyst"}
PLATFORM_ORDER = ["iOS", "iPadOS", "Mac Catalyst", "macOS", "tvOS", "watchOS", "visionOS"]

# Build settings as both Xcode project formats write them: `KEY = 17.0;` in project.pbxproj and .xcconfig
# files, `"KEY": "17.0"` in project.xcproj.
DEPLOYMENT_SETTING = re.compile(
    r'"?\b(IPHONEOS|MACOSX|TVOS|WATCHOS|XROS)_DEPLOYMENT_TARGET"?\s*[=:]\s*"?([0-9]+(?:\.[0-9]+)*)')
SWIFT_SETTINGS = {
    "SWIFT_VERSION": re.compile(r'"?\bSWIFT_VERSION"?\s*[=:]\s*"?([0-9]+(?:\.[0-9]+)*)'),
    "SWIFT_STRICT_CONCURRENCY": re.compile(r'"?\bSWIFT_STRICT_CONCURRENCY"?\s*[=:]\s*"?([A-Za-z]+)'),
    "SWIFT_DEFAULT_ACTOR_ISOLATION": re.compile(r'"?\bSWIFT_DEFAULT_ACTOR_ISOLATION"?\s*[=:]\s*"?([A-Za-z]+)'),
}
# `.macOS(.v14)`, `.macOS(.v10_15)` and `.macOS("27.0")` in a package's `platforms:`.
PACKAGE_PLATFORM = re.compile(
    r'\.(iOS|macOS|tvOS|watchOS|visionOS|macCatalyst)\(\s*(?:\.v([0-9]+(?:_[0-9]+)*)|"([0-9]+(?:\.[0-9]+)*)")\s*\)')
TOOLS_VERSION = re.compile(r"swift-tools-version\s*:?\s*([0-9]+(?:\.[0-9]+)*)")
LANGUAGE_MODES = re.compile(r"swiftLanguage(?:Modes|Versions)\s*:\s*\[([^\]]*)\]")
LANGUAGE_MODE = re.compile(r'\.v([0-9]+)|\.version\(\s*"([0-9.]+)"\s*\)')
DEFAULT_ISOLATION = re.compile(r"\.defaultIsolation\(\s*(MainActor)\.self")
# Tuist's Project.swift and XcodeGen's project.yml: `.iOS("17.0")`, `iOS: "17.0"`.
GENERATOR_PLATFORM = re.compile(r'\b(iOS|macOS|tvOS|watchOS|visionOS)\s*(?::|\()\s*"?([0-9]+(?:\.[0-9]+)*)"?')
# Other tools use the same file names (spaCy has a project.yml, Argo CD a project.yaml), so the content
# decides: a Tuist manifest imports ProjectDescription, and an XcodeGen spec has targets with a platform.
TUIST_MANIFEST = re.compile(r"^[ \t]*import[ \t]+ProjectDescription\b", re.M)
XCODEGEN_TARGETS = re.compile(r"^targets[ \t]*:", re.M)
XCODEGEN_PLATFORM = re.compile(
    r"""^[ \t]+(?:platform|supportedDestinations)[ \t]*:[ \t]*\[?[ \t]*["']?"""
    r"(?:auto|iOS|tvOS|macOS|watchOS|visionOS|macCatalyst)\b", re.M)
SWIFT_IMPORT = re.compile(
    r"^[ \t]*(?:@[A-Za-z_]+(?:\([^)\n]*\))?[ \t]+)*import[ \t]+"
    r"(?:(?:typealias|struct|class|enum|protocol|let|var|func)[ \t]+)?([A-Za-z_][A-Za-z0-9_]*)", re.M)
OBJC_IMPORT = re.compile(
    r"^[ \t]*(?:#[ \t]*(?:import|include)[ \t]*<([A-Za-z0-9_]+)/|@import[ \t]+([A-Za-z0-9_]+))", re.M)


class Project:
    """What a folder's Apple project builds for, as far as its files say."""

    def __init__(self):
        self.evidence = []     # "Swift package (Package.swift)", "Xcode project (ios/App.xcodeproj)"
        self.roots = []        # folders whose sources belong to the project
        self.targets = {}      # platform → set of deployment targets
        self.swift = []        # "tools 6.2", "language mode 5", "default isolation MainActor"
        self.frameworks = []   # Apple frameworks the sources import, most used first

    def add_target(self, platform, version):
        self.targets.setdefault(platform, set()).add(version)

    def lowest_targets(self):
        """One target per platform, the oldest: the one that decides which API needs an availability check."""
        lowest = []
        def position(name):
            return PLATFORM_ORDER.index(name) if name in PLATFORM_ORDER else len(PLATFORM_ORDER)

        for platform in sorted(self.targets, key=position):
            versions = sorted(self.targets[platform], key=version_key)
            lowest.append((platform, short_version(versions[0]), short_version(versions[-1])))
        return lowest


def find_markers(start, depth_limit=2, directory_limit=400):
    """The project files at `start`. When `start` is a repository's root with none of its own, the ones in the
    shallowest level below that has any: an app inside a larger repository, but not a folder of unrelated projects."""
    if not os.path.exists(os.path.join(start, ".git")):
        depth_limit = 0
    level = [start]
    scanned = 0
    for depth in range(depth_limit + 1):
        markers, below = [], []
        for directory in level:
            scanned += 1
            if scanned > directory_limit:
                break
            try:
                entries = sorted(os.scandir(directory), key=lambda entry: entry.name)
            except OSError:
                continue
            for entry in entries:
                name = entry.name
                try:
                    is_directory = entry.is_dir(follow_symlinks=False)
                except OSError:
                    continue
                if is_directory:
                    if name.endswith(".xcodeproj"):
                        markers.append(("xcodeproj", entry.path))
                    elif name.endswith(".xcworkspace"):
                        markers.append(("xcworkspace", entry.path))
                    elif not name.startswith(".") and name not in SKIPPED_DIRECTORIES:
                        below.append(entry.path)
                elif name == "Package.swift":
                    markers.append(("package", entry.path))
                elif name == "Project.swift":
                    if TUIST_MANIFEST.search(read_text(entry.path, 64 * 1024)):
                        markers.append(("tuist", entry.path))
                elif name in ("project.yml", "project.yaml"):
                    text = read_text(entry.path, 512 * 1024)
                    if XCODEGEN_TARGETS.search(text) and XCODEGEN_PLATFORM.search(text):
                        markers.append(("xcodegen", entry.path))
        if markers:
            # A workspace only wraps projects; it counts by itself when there is nothing else to read.
            projects = [marker for marker in markers if marker[0] != "xcworkspace"]
            return projects or markers
        level = below
    return []


def read_build_settings(text, project):
    for setting, version in DEPLOYMENT_SETTING.findall(text):
        project.add_target(SETTING_PLATFORMS[setting], version)
    facts = []
    versions = sorted(set(SWIFT_SETTINGS["SWIFT_VERSION"].findall(text)), key=version_key)
    if versions:
        modes = [version[:-2] if version.endswith(".0") else version for version in versions]
        facts.append("language mode " + ", ".join(modes))
    strict = sorted(set(value.lower() for value in SWIFT_SETTINGS["SWIFT_STRICT_CONCURRENCY"].findall(text)))
    if strict:
        facts.append("strict concurrency " + ", ".join(strict))
    isolation = sorted(set(SWIFT_SETTINGS["SWIFT_DEFAULT_ACTOR_ISOLATION"].findall(text)))
    if isolation:
        facts.append("default isolation " + ", ".join(isolation))
    return facts


def without_line_comments(text):
    return "\n".join(line for line in text.splitlines()
                     if not line.lstrip().startswith("//") or "swift-tools-version" in line)


def read_package(path, project):
    text = without_line_comments(read_text(path, 512 * 1024))
    facts = []
    tools = TOOLS_VERSION.search(text)
    if tools:
        facts.append("tools " + tools.group(1))
    for platform, enumerated, quoted in PACKAGE_PLATFORM.findall(text):
        project.add_target(PACKAGE_PLATFORMS[platform], quoted or enumerated.replace("_", "."))
    modes = set()
    for listed in LANGUAGE_MODES.findall(text):
        for enumerated, quoted in LANGUAGE_MODE.findall(listed):
            modes.add(enumerated or quoted)
    if modes:
        facts.append("language mode " + ", ".join(sorted(modes, key=version_key)))
    if DEFAULT_ISOLATION.search(text):
        facts.append("default isolation MainActor")
    return facts


def read_xcode_project(path, project):
    facts = []
    for name in ("project.pbxproj", "project.xcproj"):
        text = read_text(os.path.join(path, name), 16 * 1024 * 1024)
        if text:
            facts += read_build_settings(text, project)
    return facts


def read_generator_manifest(path, project):
    text = without_line_comments(read_text(path, 512 * 1024))
    if "deploymentTarget" not in text and "destinations" not in text:
        return
    for platform, version in GENERATOR_PLATFORM.findall(text):
        project.add_target(platform, version)


def read_configuration_files(root, project, deadline):
    """Build settings kept in .xcconfig files beside the project."""
    facts, count = [], 0
    for directory, names, files in os.walk(root):
        names[:] = [name for name in names if not name.startswith(".") and name not in SKIPPED_DIRECTORIES
                    and not name.endswith((".xcodeproj", ".xcworkspace", ".xcassets"))]
        if directory[len(root):].count(os.sep) >= 3 or time.monotonic() > deadline:
            names[:] = []
        for name in files:
            if name.endswith(".xcconfig") and count < 20:
                count += 1
                facts += read_build_settings(read_text(os.path.join(directory, name), 256 * 1024), project)
    return facts


def apple_framework_ids():
    """The ids of Apple's frameworks, from the list the documentation server keeps; None before its first search."""
    name = "developer.apple.com_tutorials_data_documentation_technologies.json.body"
    text = read_text(os.path.join(cache_directory(), name), 8 * 1024 * 1024)
    ids = set(re.findall(r'"url"\s*:\s*"\\?/documentation\\?/([a-z0-9_.-]+)"', text))
    return ids or None


def imported_modules(text):
    modules = [match for match in SWIFT_IMPORT.findall(text)]
    modules += [first or second for first, second in OBJC_IMPORT.findall(text)]
    return modules


def read_frameworks(roots, deadline, file_limit=400):
    """The Apple frameworks the project's sources import, most used first."""
    counts, local, seen = {}, set(), 0
    for root in roots:
        for directory, names, files in os.walk(root):
            bundles = (".xcodeproj", ".xcworkspace", ".xcassets", ".bundle", ".framework")
            names[:] = sorted(name for name in names if not name.startswith(".") and name not in SKIPPED_DIRECTORIES
                              and not name.endswith(bundles))
            if os.path.basename(directory) in ("Sources", "Tests"):
                local.update(names)  # a package's own modules are named for these folders
            if directory[len(root):].count(os.sep) >= 6:
                names[:] = []
            for name in sorted(files):
                if not name.endswith((".swift", ".m", ".mm", ".h")):
                    continue
                if seen >= file_limit or time.monotonic() > deadline:
                    break
                seen += 1
                for module in set(imported_modules(read_text(os.path.join(directory, name), 8 * 1024))):
                    counts[module] = counts.get(module, 0) + 1
            if seen >= file_limit or time.monotonic() > deadline:
                break
    known = apple_framework_ids()
    frameworks = []
    for module in sorted(counts, key=lambda name: (-counts[name], name)):
        if module in local or module in ("XCTest", "Testing", "PackageDescription", "Swift"):
            continue
        if known is not None and module.lower() not in known and module != "Cocoa":
            continue
        frameworks.append(module)
    return frameworks[:10]


def find_project(start, budget=0.8):
    """The Apple project at `start`, or None when there is none."""
    deadline = time.monotonic() + budget
    start = os.path.realpath(start)
    markers = find_markers(start)
    if not markers:
        return None
    project = Project()
    facts = []
    for kind, path in markers[:6]:
        relative = plain(os.path.relpath(path, start))
        root = os.path.dirname(path)
        if root not in project.roots:
            project.roots.append(root)
        if kind == "package":
            project.evidence.append("Swift package (%s)" % relative)
            facts += read_package(path, project)
        elif kind == "xcodeproj":
            project.evidence.append("Xcode project (%s)" % relative)
            facts += read_xcode_project(path, project)
        elif kind == "xcworkspace":
            project.evidence.append("Xcode workspace (%s)" % relative)
        elif kind == "tuist":
            project.evidence.append("Tuist project (%s)" % relative)
            read_generator_manifest(path, project)
        elif kind == "xcodegen":
            project.evidence.append("XcodeGen project (%s)" % relative)
            read_generator_manifest(path, project)
    for root in project.roots:
        facts += read_configuration_files(root, project, deadline)
    for fact in facts:
        if fact not in project.swift:
            project.swift.append(fact)
    project.frameworks = read_frameworks(project.roots, deadline)
    return project


def targets_argument(project):
    return json.dumps(["%s %s" % (platform, lowest) for platform, lowest, _ in project.lowest_targets()])


def describe(project):
    """The facts about the project, one per line."""
    lines = ["- Project: " + "; ".join(project.evidence)]
    targets = project.lowest_targets()
    if targets:
        shown = []
        for platform, lowest, highest in targets:
            spread = "" if lowest == highest else " (its targets range up to %s)" % highest
            shown.append("%s %s" % (platform, lowest) + spread)
        lines.append("- Deployment targets: " + ", ".join(shown))
    else:
        lines.append("- Deployment targets: none found in the project files. Find them, or ask, before assuming one.")
    if project.swift:
        lines.append("- Swift: " + ", ".join(project.swift))
    if project.frameworks:
        lines.append("- Apple frameworks imported: " + ", ".join(project.frameworks))
    return lines


def session_brief(project):
    targets = project.lowest_targets()
    with_targets = ' and "targets": %s' % targets_argument(project) if targets else " and the deployment targets"
    return "\n".join(
        ["Apple project (found by the apple-developer-docs plugin):"] + describe(project) + [
            "",
            "Apple changes its API and guidance every year, and what you remember of them is older than the SDK "
            "this project builds with. When you write, change or review code here that calls Apple API:",
            "1. Before relying on an API you have not verified in this session, check it against the live "
            "documentation. check_apple_api takes every symbol the change uses%s, and answers with each "
            "one's declaration, availability and deprecation in a few lines." % with_targets,
            "2. Do not add API the documentation marks deprecated; use the replacement it names. Put API newer "
            "than a deployment target inside an availability check.",
            "3. For anything introduced in a recent OS release, a Human Interface Guidelines question, an "
            "Info.plist key or an entitlement, read the page (search_apple_docs, then read_apple_doc) instead "
            "of recalling it.",
            "The tools are %s*; the apple-developer-docs:apple-docs skill has the whole workflow. Work that "
            "depends on no Apple or Swift API detail needs no lookup." % TOOL_PREFIX,
        ])


def subagent_brief(project):
    targets = project.lowest_targets()
    facts = []
    if targets:
        facts.append("deployment targets " + ", ".join("%s %s" % (platform, lowest) for platform, lowest, _ in targets))
    if project.swift:
        facts.append("Swift " + ", ".join(project.swift))
    with_targets = ' and "targets": %s' % targets_argument(project) if targets else ""
    return (
        "Apple project (apple-developer-docs plugin): " + "; ".join(project.evidence + facts) + ". "
        "If this task writes, changes or reviews code that calls Apple API, verify that API against the live "
        "documentation before relying on it: check_apple_api with the symbols%s (tools: %s*). Do not add "
        "deprecated API, and put API newer than a deployment target inside an availability check. A task that "
        "depends on no Apple API needs no lookup." % (with_targets, TOOL_PREFIX))


# ---------------------------------------------------------------------------------------------------------
# The edit check: deprecated API in new code

SOURCE_EXTENSIONS = (".swift", ".m", ".mm", ".h")
TYPE_KINDS = {"class", "struct", "protocol", "enum", "typealias", "macro", "actor"}
DECLARATION_WORDS = {
    "func", "var", "let", "static", "class", "case", "typealias", "associatedtype", "macro", "operator", "prefix",
    "postfix", "infix", "mutating", "nonmutating", "convenience", "required", "final", "override", "nonisolated",
    "optional", "dynamic", "struct", "enum", "protocol", "actor", "@objc", "@mainactor",
}
# Importing one of these also brings in the frameworks it is built on.
IMPLIED_SCOPES = {
    "swiftui": ["uikit", "appkit", "foundation"], "uikit": ["foundation"], "appkit": ["foundation"],
    "cocoa": ["appkit", "foundation"],
}
FINDING_LIMIT = 8
# The shape of what read_index keeps in the plugin's data folder; a file of another shape is rebuilt.
INDEX_FORMAT = 2
# A member that is called: `.foregroundColor(.red)` anywhere, or `.tabItem { … }` at the start of a line,
# as modifiers are chained. Elsewhere a name before "{" is a property before a block: `if options.colorScheme {`.
CALLED_MEMBER = re.compile(r"\.([a-z][A-Za-z0-9_]*)\s*\(|^[ \t]*\.([a-z][A-Za-z0-9_]*)[ \t]*\{", re.M)


def cache_directory():
    """Where the documentation server keeps its indexes. The server asks Foundation for the user's caches
    folder, and Foundation takes the home folder from the user's account, not from HOME, so this does too.
    APPLE_DOCS_CACHE points the tests at a folder of their own."""
    if os.environ.get("APPLE_DOCS_CACHE"):
        return os.environ["APPLE_DOCS_CACHE"]
    home = os.environ.get("CFFIXED_USER_HOME")
    if not home:
        try:
            import pwd
            home = pwd.getpwuid(os.getuid()).pw_dir
        except (ImportError, KeyError):
            home = os.path.expanduser("~")
    return os.path.join(home, "Library", "Caches", "apple-docs-mcp")


def index_path(scope):
    """Where the documentation server stores a framework's index (`Fetcher.storeName` in the server)."""
    return os.path.join(cache_directory(), "developer.apple.com_tutorials_data_index_" + scope + ".body")


def symbol_name(title):
    """A symbol's own name from its index title: "var button: NSStatusBarButton?" → "button"."""
    for word in title.split(" "):
        if word.lower() not in DECLARATION_WORDS:
            match = re.match(r"[^(:<]+", word)
            return match.group(0) if match else word
    return title


def read_index(scope):
    """What a framework's index says is deprecated, or None when the server hasn't stored that index.

    `types` are the type names all of whose pages are deprecated, and `methods` likewise for method names,
    each with one of its pages. `current` are the names of the methods that are not deprecated, which rule
    out a name another framework still offers.
    """
    path = index_path(scope)
    try:
        status = os.stat(path)
    except OSError:
        return None
    stamp = "%d:%d" % (status.st_mtime_ns, status.st_size)
    derived = None
    if os.environ.get("CLAUDE_PLUGIN_DATA"):
        derived = os.path.join(os.environ["CLAUDE_PLUGIN_DATA"], "hooks", scope + ".json")
        try:
            with open(derived, encoding="utf-8") as file:
                kept = json.load(file)
            if kept.get("stamp") == stamp and kept.get("format") == INDEX_FORMAT:
                return kept
        except (OSError, ValueError):
            pass

    with open(path, encoding="utf-8") as file:
        index = json.load(file)
    counts = {"types": {}, "methods": {}}
    seen = set()

    def walk(nodes):
        for node in nodes:
            title, page, kind = node.get("title"), node.get("path"), node.get("type")
            if title and page and kind != "groupMarker" and page not in seen:
                seen.add(page)
                group = "types" if kind in TYPE_KINDS else "methods" if kind in ("method", "func") else None
                if group:
                    record = counts[group].setdefault(title if group == "types" else symbol_name(title), [0, 0, page])
                    record[0] += 1
                    record[1] += bool(node.get("deprecated"))
            walk(node.get("children") or [])

    languages = index.get("interfaceLanguages") or {}
    walk(languages.get("swift") or languages.get("occ") or [])
    result = {
        "format": INDEX_FORMAT, "stamp": stamp, "scope": scope,
        "types": {name: record[2] for name, record in counts["types"].items() if record[0] == record[1]},
        "methods": {name: record[2] for name, record in counts["methods"].items() if record[0] == record[1]},
        "current": sorted(name for name, record in counts["methods"].items() if record[0] != record[1]),
        "changed": index_changed(path),
    }
    if derived:
        try:
            os.makedirs(os.path.dirname(derived), exist_ok=True)
            temporary = derived + ".%d" % os.getpid()
            with open(temporary, "w", encoding="utf-8") as file:
                json.dump(result, file)
            os.replace(temporary, derived)
        except OSError:
            pass
    return result


def index_changed(path):
    """When Apple last changed the index, as "12 Nov 2026"; "" when the server didn't record it."""
    try:
        with open(path[:-len(".body")] + ".meta.json", encoding="utf-8") as file:
            parts = (json.load(file).get("lastModified") or "").split(" ")
    except (OSError, ValueError):
        return ""
    return " ".join(parts[1:4]) if len(parts) >= 4 else ""


def code_only(text):
    """Source without its comments and string literals, where a symbol's name is only being talked about."""
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    text = re.sub(r'"""(?:.|\n)*?"""', '""', text)
    text = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', text)
    return re.sub(r"//[^\n]*", " ", text)


def distinctive(name):
    """A method name unlikely to be someone else's: at least two words, like foregroundColor, not cancel."""
    return len(name) >= 7 and re.search(r"[a-z][A-Z]", name) is not None


def introduced_text(event):
    """The code an edit added, and the code it replaced."""
    tool_input = event.get("tool_input") or {}
    response = event.get("tool_response") if isinstance(event.get("tool_response"), dict) else {}
    if isinstance(tool_input.get("content"), str):  # Write
        original = response.get("originalFile")
        return tool_input["content"], original if isinstance(original, str) else ""
    if isinstance(tool_input.get("edits"), list):  # MultiEdit
        edits = [edit for edit in tool_input["edits"] if isinstance(edit, dict)]
        return ("\n".join(str(edit.get("new_string") or "") for edit in edits),
                "\n".join(str(edit.get("old_string") or "") for edit in edits))
    return str(tool_input.get("new_string") or ""), str(tool_input.get("old_string") or "")


def uses_type(name, code):
    """Whether code names the type itself, not a member or a longer name that contains it."""
    return re.search(r"(?<![\w.])" + re.escape(name) + r"(?![\w])", code) is not None


def project_root(path, cwd):
    """The folder to search for the project's own declarations: the nearest one above the file that looks
    like a project."""
    directory = os.path.dirname(path)
    current = directory
    for _ in range(8):
        try:
            names = os.listdir(current)
        except OSError:
            break
        if ("Package.swift" in names or ".git" in names
                or any(name.endswith((".xcodeproj", ".xcworkspace")) for name in names)):
            return current
        parent = os.path.dirname(current)
        if parent == current:
            break
        current = parent
    if cwd and os.path.commonpath([os.path.realpath(cwd), os.path.realpath(path)]) == os.path.realpath(cwd):
        return cwd
    return directory


def declared_in_project(names, root, budget=0.25, file_limit=3000):
    """Which of the names the project declares itself, so that its own `Alert` isn't taken for SwiftUI's."""
    if not names:
        return set()
    pattern = re.compile(r"\b(?:struct|class|enum|protocol|actor|typealias|func)\s+("
                         + "|".join(sorted(map(re.escape, names))) + r")\b")
    deadline = time.monotonic() + budget
    found, seen = set(), 0
    for directory, folders, files in os.walk(root):
        # Checked in every folder, not only where there is a Swift file: a large tree can have few of them.
        if time.monotonic() > deadline:
            return found
        folders[:] = [name for name in folders if not name.startswith(".") and name not in SKIPPED_DIRECTORIES]
        for name in files:
            if not name.endswith(".swift"):
                continue
            seen += 1
            if seen > file_limit or time.monotonic() > deadline:
                return found
            found.update(pattern.findall(code_only(read_text(os.path.join(directory, name), 512 * 1024))))
            if len(found) == len(names):
                return found
    return found


def deprecated_api(event):
    """The deprecated API an edit introduced: a list of (name, framework scope, URL), and when the indexes
    last changed."""
    tool_input = event.get("tool_input") or {}
    path = tool_input.get("file_path")
    if not isinstance(path, str) or not path.endswith(SOURCE_EXTENSIONS):
        return [], ""
    added, replaced = introduced_text(event)
    added, replaced = code_only(added), code_only(replaced)
    if not added.strip():
        return [], ""

    # The file's imports say which frameworks its names can come from.
    written = tool_input.get("content")
    whole = read_text(path, 2 * 1024 * 1024) or (written if isinstance(written, str) else "")
    imported = []
    for module in imported_modules(whole):
        scope = module.lower()
        for name in [scope] + IMPLIED_SCOPES.get(scope, []):
            if name not in imported:
                imported.append(name)
    if not imported:
        return [], ""
    if path.endswith(".swift") and "swift" not in imported:
        imported.append("swift")
    indexes = {}
    for scope in imported:
        try:
            index = read_index(scope)
        except (OSError, ValueError) as error:
            debug("couldn't read the %s index: %s" % (scope, error))
            index = None
        if index:
            indexes[scope] = index
    if not indexes:
        debug("no stored index for " + ", ".join(imported))
        return [], ""

    words = set(re.findall(r"[A-Za-z_][A-Za-z0-9_]*", added))
    called = set(first or second for first, second in CALLED_MEMBER.findall(added))
    called_before = set(first or second for first, second in CALLED_MEMBER.findall(replaced))
    candidates = {}  # name → (scope, page, is a method)
    for scope, index in indexes.items():
        for name, page in index["types"].items():
            if name in candidates or name.split(".")[0] not in words:
                continue
            if uses_type(name, added) and not uses_type(name, replaced):
                candidates[name] = (scope, page, False)
    # Method names are checked for SwiftUI only, whose modifiers are called on values of any type; a name
    # that some other framework in the file still offers is not reported.
    swiftui = indexes.get("swiftui")
    if swiftui and "swiftui" in [module.lower() for module in imported_modules(whole)]:
        for name in sorted(called - called_before):
            page = swiftui["methods"].get(name)
            if not page or name in candidates or not distinctive(name):
                continue
            if any(name in index["current"] for index in indexes.values()):
                continue
            candidates[name] = ("swiftui", page, True)
    if not candidates:
        return [], ""

    # A name the file or the project declares is the project's own.
    own = declared_in_project(set(name.split(".")[-1] for name in candidates), project_root(path, event.get("cwd")))
    findings = [(name + ("(…)" if method else ""), scope, SITE + page)
                for name, (scope, page, method) in sorted(candidates.items()) if name.split(".")[-1] not in own]
    changed = sorted(set(indexes[scope]["changed"] for _, scope, _ in findings if indexes[scope]["changed"]))
    return findings, ", ".join(changed)


def edit_note(event):
    findings, changed = deprecated_api(event)
    if not findings:
        return None
    path = (event.get("tool_input") or {}).get("file_path", "")
    shown = ["`%s` (%s): %s" % finding for finding in findings[:FINDING_LIMIT]]
    if len(findings) > FINDING_LIMIT:
        shown.append("and %d more" % (len(findings) - FINDING_LIMIT))
    return (
        "apple-developer-docs: this edit to %s uses API that Apple's documentation index marks deprecated%s:\n- %s\n"
        "Confirm each with check_apple_api, which names the replacement and the OS versions involved. Then use "
        "the replacement, or tell the user why the deprecated API stays. This note is advisory, and it matches "
        "by name: a name that belongs to another library is not a finding."
        % (plain(os.path.basename(path)), " (index last changed %s)" % changed if changed else "", "\n- ".join(shown)))


# ---------------------------------------------------------------------------------------------------------

def run(mode, event):
    """The note to add to the model's context for this hook, or None."""
    if mode in ("session-brief", "subagent-brief"):
        if not option_enabled("session_brief"):
            return None
        project = find_project(event.get("cwd") or os.getcwd())
        if project is None:
            debug("no Apple project at " + str(event.get("cwd")))
            return None
        return session_brief(project) if mode == "session-brief" else subagent_brief(project)
    if mode == "edit-check":
        return edit_note(event) if option_enabled("edit_check") else None
    return None


def main(arguments):
    mode = arguments[1] if len(arguments) > 1 else ""
    event_names = {"session-brief": "SessionStart", "subagent-brief": "SubagentStart", "edit-check": "PostToolUse"}
    try:
        event = json.loads(sys.stdin.read() or "{}")
        note = run(mode, event) if isinstance(event, dict) else None
        if note:
            sys.stdout.write(json.dumps(
                {"hookSpecificOutput": {"hookEventName": event_names[mode], "additionalContext": note}}) + "\n")
    except Exception as error:  # whatever went wrong, the session carries on without the note
        debug("%s: %s" % (type(error).__name__, error))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
