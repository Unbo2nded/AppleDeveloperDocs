import Foundation

/// One page in a documentation index.
public struct IndexEntry: Sendable {
    public let title: String
    public let url: String
    public let kind: String
    public let parent: String?
    public let deprecated: Bool
    public let beta: Bool
    let titleKey: String
    /// The symbol's name alone: "var button: NSStatusBarButton?" → "button".
    let nameKey: String
    let contextKey: String

    public init(title: String, url: String, kind: String, parent: String?, deprecated: Bool = false, beta: Bool = false) {
        self.title = title
        self.url = url
        self.kind = kind
        self.parent = parent
        self.deprecated = deprecated
        self.beta = beta
        titleKey = title.lowercased()
        nameKey = Self.proseKinds.contains(kind) ? titleKey : Self.name(of: titleKey)
        contextKey = ((parent ?? "") + " " + title).lowercased()
    }

    /// Pages whose titles are prose, not declarations.
    static let proseKinds: Set<String> = [
        "article", "collection", "collectionGroup", "sampleCode", "guideline", "overview", "tutorial", "project",
    ]

    static let declarationWords: Set<Substring> = [
        "func", "var", "let", "static", "class", "case", "typealias", "associatedtype", "macro", "operator",
        "prefix", "postfix", "infix", "mutating", "nonmutating", "convenience", "required", "final", "override",
        "nonisolated", "optional", "dynamic", "struct", "enum", "protocol", "actor", "@objc", "@mainactor",
    ]

    /// Index titles of symbols read like declarations; the name is the first word that isn't a keyword,
    /// up to its argument list, type annotation or generic clause.
    static func name(of title: String) -> String {
        let words = title.split(separator: " ")
        guard let word = words.first(where: { !declarationWords.contains($0) }) else { return title }
        let end = word.firstIndex(where: { "(:<".contains($0) }) ?? word.endIndex
        return word[..<end].isEmpty ? String(word) : String(word[..<end])
    }

    /// The pages of a DocC navigator index — the file a documentation site's sidebar is built from.
    static func entries(fromIndex index: JSON, siteRoot: String) -> [IndexEntry] {
        let languages = index["interfaceLanguages"]
        let swift = languages?["swift"]?.items ?? []
        let roots = swift.isEmpty ? (languages?["occ"]?.items ?? []) : swift
        var entries: [IndexEntry] = []
        var seen = Set<String>()
        func walk(_ nodes: [JSON], parent: String?) {
            for node in nodes {
                var childParent = parent
                if let title = node["title"]?.string, let path = node["path"]?.string,
                    node["type"]?.string != "groupMarker"
                {
                    let url = path.hasPrefix("https://") ? path : siteRoot + path
                    if seen.insert(url).inserted {
                        entries.append(
                            IndexEntry(
                                title: title, url: url, kind: node["type"]?.string ?? "", parent: parent,
                                deprecated: node["deprecated"]?.bool ?? false, beta: node["beta"]?.bool ?? false))
                    }
                    childParent = title
                }
                walk(node["children"]?.items ?? [], parent: childParent)
            }
        }
        walk(roots, parent: nil)
        return entries
    }
}

/// A searchable source: a framework's sidebar index on developer.apple.com, or a Swift project DocC site's.
struct IndexSource {
    let url: URL
    let siteRoot: String

    static let named: [String: (index: String, siteRoot: String)] = [
        "swift-book": ("https://docs.swift.org/swift-book/index/index.json", "https://docs.swift.org/swift-book"),
        "swift-migration": ("https://www.swift.org/migration/index/index.json", "https://www.swift.org/migration"),
        "swiftpm": ("https://docs.swift.org/swiftpm/index/index.json", "https://docs.swift.org/swiftpm"),
    ]

    init?(scope: String) {
        if let source = Self.named[scope], let url = URL(string: source.index) {
            self.url = url
            siteRoot = source.siteRoot
            return
        }
        guard scope.range(of: "^[a-z0-9][a-z0-9_.-]*$", options: .regularExpression) != nil,
            let url = URL(string: "https://developer.apple.com/tutorials/data/index/" + scope)
        else { return nil }
        self.url = url
        siteRoot = "https://developer.apple.com"
    }
}

public struct LoadedScope: Sendable {
    public let scope: String
    public let entries: [IndexEntry]
    /// When the source last changed it, and that it was checked just now.
    public let freshness: String
}

public struct Technology: Sendable {
    public let title: String
    /// The id to use as a search scope: the last part of /documentation/<id>. Empty for pages elsewhere.
    public let id: String
    public let url: String
    public let group: String
    public let summary: String
    public let tags: [String]
}

/// Parsed indexes, kept for as long as the server reports the same version of them.
actor ParsedIndexes {
    private var parsed: [URL: (version: String, entries: [IndexEntry])] = [:]
    private var loading: [String: Task<LoadedScope, any Error>] = [:]

    /// Runs `load` once for concurrent requests of the same scope, so parallel searches share one download.
    func shared(_ scope: String, _ load: @escaping @Sendable () async throws -> LoadedScope) async throws -> LoadedScope {
        if let running = loading[scope] { return try await running.value }
        let task = Task { try await load() }
        loading[scope] = task
        defer { loading[scope] = nil }
        return try await task.value
    }

    func entries(for url: URL, version: String) -> [IndexEntry]? {
        guard let hit = parsed[url], hit.version == version else { return nil }
        return hit.entries
    }

    func keep(_ entries: [IndexEntry], for url: URL, version: String) {
        parsed[url] = (version, entries)
    }
}

/// A page fetched while walking the guidelines. A struct rather than a tuple: see `ScopeOutcome`.
struct FetchedPage: Sendable {
    let node: JSON
    let offline: Bool
}

public struct DocsIndexes: Sendable {
    public static let technologiesURL = URL(
        string: "https://developer.apple.com/tutorials/data/documentation/technologies.json")!

    let fetcher: Fetcher
    let parsed = ParsedIndexes()

    public init(fetcher: Fetcher) {
        self.fetcher = fetcher
    }

    public func load(_ scope: String) async throws -> LoadedScope {
        try await parsed.shared(scope) { try await loadAlone(scope) }
    }

    func loadAlone(_ scope: String) async throws -> LoadedScope {
        switch scope {
        case "hig": return try await loadHumanInterfaceGuidelines()
        case "technologies": return try await loadTechnologies()
        default: break
        }
        guard let source = IndexSource(scope: scope) else {
            throw ToolError("\"\(scope)\" is not a framework id or a known scope.")
        }
        let stored: Fetcher.Stored
        do {
            stored = try await fetcher.fetchRevalidated(source.url)
        } catch FetchError.status(404, _) {
            throw ToolError(
                "No documentation index for \"\(scope)\". Framework ids are the last part of "
                    + "developer.apple.com/documentation/<id>; list_apple_technologies lists them.")
        }
        let entries: [IndexEntry]
        if let cached = await parsed.entries(for: source.url, version: stored.version) {
            entries = cached
        } else {
            entries = IndexEntry.entries(fromIndex: try JSON(parsing: stored.data), siteRoot: source.siteRoot)
            await parsed.keep(entries, for: source.url, version: stored.version)
        }
        return LoadedScope(scope: scope, entries: entries, freshness: Freshness.describe(stored, name: scope))
    }

    /// Apple publishes no sidebar index for the Human Interface Guidelines, so this walks its collection pages.
    func loadHumanInterfaceGuidelines() async throws -> LoadedScope {
        let origin = "https://developer.apple.com"
        let fetcher = self.fetcher
        var entries: [IndexEntry] = []
        var seen = Set<String>()
        var frontier = ["/design/human-interface-guidelines"]
        var offline = false
        var depth = 0
        while !frontier.isEmpty, depth < 4 {
            depth += 1
            let pages = try await withThrowingTaskGroup(of: FetchedPage.self) { group in
                for path in frontier {
                    group.addTask {
                        guard let url = URL(string: origin + "/tutorials/data" + path + ".json") else {
                            throw FetchError.invalid(path)
                        }
                        let stored = try await fetcher.fetchRevalidated(url)
                        return FetchedPage(node: try JSON(parsing: stored.data), offline: stored.offline)
                    }
                }
                var results: [FetchedPage] = []
                for try await result in group { results.append(result) }
                return results
            }
            var next: [String] = []
            for fetched in pages {
                offline = offline || fetched.offline
                let page = fetched.node
                let pageTitle = page["metadata"]?["title"]?.string
                let references = page["references"]?.object ?? [:]
                for section in page["topicSections"]?.items ?? [] {
                    for identifier in section["identifiers"]?.strings ?? [] {
                        guard let reference = references[identifier], let path = reference["url"]?.string,
                            path.hasPrefix("/design/")
                        else { continue }
                        let url = origin + path
                        guard seen.insert(url).inserted else { continue }
                        let role = reference["role"]?.string ?? "article"
                        entries.append(
                            IndexEntry(
                                title: reference["title"]?.string ?? path, url: url,
                                kind: role == "article" ? "guideline" : role, parent: pageTitle))
                        if role.hasPrefix("collection") { next.append(path) }
                    }
                }
            }
            frontier = next
        }
        let freshness =
            "hig (\(entries.count) pages)" + (offline ? " — offline, some pages from the last check" : "")
        return LoadedScope(scope: "hig", entries: entries, freshness: freshness)
    }

    func loadTechnologies() async throws -> LoadedScope {
        let (technologies, stored) = try await technologies()
        let entries = technologies.map {
            IndexEntry(title: $0.title, url: $0.url, kind: "framework", parent: $0.group)
        }
        return LoadedScope(
            scope: "technologies", entries: entries, freshness: Freshness.describe(stored, name: "technologies"))
    }

    /// Apple's list of frameworks and technologies, as on developer.apple.com/documentation/technologies.
    public func technologies() async throws -> ([Technology], Fetcher.Stored) {
        let stored = try await fetcher.fetchRevalidated(Self.technologiesURL)
        let node = try JSON(parsing: stored.data)
        let renderer = DocCRenderer(node: node, siteRoot: "https://developer.apple.com")
        let references = node["references"]?.object ?? [:]
        var list: [Technology] = []
        for section in node["sections"]?.items ?? [] where section["kind"]?.string == "technologies" {
            for group in section["groups"]?.items ?? [] {
                let groupName = group["name"]?.string ?? ""
                for technology in group["technologies"]?.items ?? [] {
                    guard let title = technology["title"]?.string,
                        let identifier = technology["destination"]?["identifier"]?.string,
                        let reference = references[identifier], let link = renderer.href(reference)
                    else { continue }
                    let path = reference["url"]?.string ?? ""
                    let id = path.hasPrefix("/documentation/") ? String(path.dropFirst("/documentation/".count)) : ""
                    list.append(
                        Technology(
                            title: title, id: id, url: link, group: groupName,
                            summary: renderer.inline(reference["abstract"]?.items ?? []),
                            tags: technology["tags"]?.strings ?? []))
                }
            }
        }
        return (list, stored)
    }
}

enum Freshness {
    static func describe(_ stored: Fetcher.Stored, name: String) -> String {
        var text = name
        if let lastModified = stored.lastModified { text += " (last changed \(shortDate(lastModified)))" }
        if stored.offline { text += " — offline, using the copy from the last check" }
        return text
    }

    /// "Fri, 30 Oct 2026 05:21:23 GMT" → "30 Oct 2026"
    static func shortDate(_ httpDate: String) -> String {
        let parts = httpDate.split(separator: " ")
        return parts.count >= 4 ? parts[1...3].joined(separator: " ") : httpDate
    }
}

public enum Searcher {
    static let typeKinds: Set<String> = [
        "class", "struct", "protocol", "enum", "module", "framework", "article", "collection", "sampleCode",
        "typealias", "macro", "guideline", "collectionGroup",
    ]

    static let kindNames: [String: String] = [
        "func": "function", "var": "variable", "init": "initializer", "typealias": "type alias",
        "associatedtype": "associated type", "sampleCode": "sample code", "module": "framework",
        "op": "operator", "collectionGroup": "collection",
    ]

    public static func kindName(_ kind: String) -> String { kindNames[kind] ?? kind }

    /// Ranks entries whose title matches the query: exact, then name before the argument list, then prefix,
    /// then substring, then every word of the query in the title or its parent's title.
    public static func rank(_ query: String, in entries: [IndexEntry], limit: Int) -> [IndexEntry] {
        let needle = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = needle.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var scored: [(score: Int, order: Int, entry: IndexEntry)] = []
        var seen = Set<String>()
        for (order, entry) in entries.enumerated() {
            guard var score = score(entry, needle: needle, words: words), seen.insert(entry.url).inserted else {
                continue
            }
            if typeKinds.contains(entry.kind) { score += 30 }
            if entry.deprecated { score -= 150 }
            scored.append((score, order, entry))
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }
        return scored.prefix(limit).map(\.entry)
    }

    static func score(_ entry: IndexEntry, needle: String, words: [String]) -> Int? {
        let title = entry.titleKey
        if title == needle { return 1000 }
        if entry.nameKey == needle { return 900 }
        if entry.nameKey.hasPrefix(needle) || title.hasPrefix(needle) {
            return 700 - min(max(entry.nameKey.count - needle.count, 0), 150)
        }
        if title.contains(needle) { return 500 - min(title.count, 150) }
        guard !words.isEmpty, words.allSatisfy({ entry.contextKey.contains($0) }) else { return nil }
        return 300 - min(title.count, 150)
    }
}
