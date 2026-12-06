import Foundation

public struct ToolError: Error, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

public struct ToolOutput: Sendable {
    public let text: String
    public let isError: Bool
}

/// One scope's result in a search. A struct, not a tuple: under Swift 6.4.2 a task group whose
/// children return `(String, Result<_, any Error>)` yields nothing to `for await`.
struct ScopeOutcome: Sendable {
    let scope: String
    let loaded: LoadedScope?
    let problem: String?
}

/// The tools agents call. Every page is fetched from its source when the tool runs.
public final class DocsTools: Sendable {
    public static let builtInScopes = ["swift", "foundation", "swiftui", "appkit", "uikit", "swift-book"]

    let fetcher: Fetcher
    let indexes: DocsIndexes
    let defaultScopes: [String]

    public init(fetcher: Fetcher = Fetcher(), defaultScopes: [String]? = nil) {
        self.fetcher = fetcher
        indexes = DocsIndexes(fetcher: fetcher)
        let configured = (ProcessInfo.processInfo.environment["APPLE_DOCS_SCOPES"] ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        self.defaultScopes = defaultScopes ?? (configured.isEmpty ? Self.builtInScopes : configured)
    }

    public static let instructions = """
        Live documentation from Apple (developer.apple.com) and the Swift project (docs.swift.org, swift.org, \
        and the swiftlang/swift-evolution repository), fetched from those sources when you call a tool, so it \
        reflects what they publish today rather than what you remember. Apple adds API, deprecates API and \
        changes its guidance every year, and some of that happened after your training data ends.

        Consult it when you write, change or review code for an Apple platform and the work depends on any of \
        these: an API you have not verified in this conversation (its exact declaration, the OS versions it is \
        available on, whether it is deprecated and what replaces it); anything introduced or changed in a \
        recent OS, Xcode or Swift release; an Info.plist key, entitlement or capability; a Human Interface \
        Guidelines rule; a Swift language rule or Swift Evolution proposal; an App Review guideline. Work that \
        depends on none of these needs no lookup.

        Typical use: check_apple_api verifies several symbols in one call (declaration, availability, \
        deprecation) against the project's deployment targets. search_apple_docs finds a symbol or article by \
        title, and read_apple_doc reads a result's URL; links inside a page can be passed straight back to \
        read_apple_doc. Search matches titles in the documentation indexes, not full text: search for the type \
        or member name, or read a framework's page and follow its Topics. Where a page and your memory disagree, \
        follow the page, and give its URL when you rely on it. Each result starts with the URL it came from and \
        when it was fetched.
        """

    // MARK: Tool definitions

    static let searchTool: JSON = [
        "name": "search_apple_docs",
        "title": "Search Apple developer documentation",
        "description": """
            Find Apple API symbols, articles and sample code by title, using the live documentation indexes \
            developer.apple.com's sidebar is built from, plus the Swift book, the Swift 6 migration guide, the \
            SwiftPM documentation and the Human Interface Guidelines. Matches titles (and the parent's title), \
            not full text. Returns URLs to read with read_apple_doc.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "query": [
                    "type": "string",
                    "description":
                        "A symbol, member or article title, like \"NSStatusItem\", \"NSStatusItem button\", \"frame(width:\" or \"Adopting Liquid Glass\".",
                ],
                "scopes": [
                    "type": "array", "items": ["type": "string"],
                    "description": """
                        Where to search. Framework ids as in developer.apple.com/documentation/<id> ("appkit", \
                        "swiftui", "quartzcore", …; list_apple_technologies lists them), or "hig", "swift-book", \
                        "swift-migration", "swiftpm". Default: swift, foundation, swiftui, appkit, uikit, swift-book.
                        """,
                ],
                "limit": [
                    "type": "integer", "minimum": 1, "maximum": 100,
                    "description": "Most results to return (default 20).",
                ],
            ],
            "required": ["query"],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    static let readTool: JSON = [
        "name": "read_apple_doc",
        "title": "Read an Apple or Swift documentation page",
        "description": """
            Read a documentation page live from Apple or the Swift project, as Markdown: API reference \
            (declaration, availability, discussion, topics, relationships), articles, sample code, release notes, \
            technotes, the Human Interface Guidelines, the Swift book, swift.org's guides and other \
            developer.apple.com pages such as the App Store Review Guidelines. Accepts a developer.apple.com, \
            docs.swift.org or swift.org URL, or a path like "appkit/nsstatusitem" or "/documentation/swiftui/view". \
            Long pages come in parts: pass page to get the next one.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "url": ["type": "string", "description": "The page's URL or documentation path."],
                "page": ["type": "integer", "minimum": 1, "description": "Which part of a long page (default 1)."],
            ],
            "required": ["url"],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    static let technologiesTool: JSON = [
        "name": "list_apple_technologies",
        "title": "List Apple frameworks and technologies",
        "description": """
            List Apple's frameworks and technologies live from developer.apple.com/documentation/technologies, \
            with the ids search_apple_docs takes as scopes. Pass filter to narrow the list and see summaries.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "filter": [
                    "type": "string",
                    "description": "Only technologies whose name, id, summary or tags contain this text.",
                ]
            ],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    static let videosTool: JSON = [
        "name": "list_wwdc_videos",
        "title": "List WWDC session videos",
        "description":
            "List the session videos of a WWDC (or another developer.apple.com/videos event), live from developer.apple.com.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "event": [
                    "type": "string",
                    "description": "The event as in developer.apple.com/videos/<event>, like \"wwdc2025\". Default: the latest WWDC.",
                ],
                "filter": [
                    "type": "string", "description": "Only videos whose title or topic contains this text.",
                ],
            ],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    static let videoTool: JSON = [
        "name": "read_wwdc_video",
        "title": "Read a WWDC session's transcript",
        "description":
            "Read a developer.apple.com video's title, summary and full transcript with timestamps, live from developer.apple.com.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "video": [
                    "type": "string",
                    "description": "The video's developer.apple.com/videos/play/… URL, or event/number like \"wwdc2025/219\".",
                ],
                "page": ["type": "integer", "minimum": 1, "description": "Which part of a long transcript (default 1)."],
            ],
            "required": ["video"],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    static let evolutionTool: JSON = [
        "name": "swift_evolution",
        "title": "Swift Evolution proposals",
        "description": """
            Search Swift Evolution proposals with their current status from swift.org's feed, or read one \
            proposal in full from the swiftlang/swift-evolution repository. Pass id to read one; otherwise \
            query and/or status to list matching proposals, newest first.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "id": ["type": "string", "description": "A proposal to read in full, like \"SE-0430\" or \"430\"."],
                "query": ["type": "string", "description": "Words that must all appear in the id, title or summary."],
                "status": [
                    "type": "string",
                    "description": "Only proposals whose state contains this, like \"implemented\", \"accepted\" or \"review\".",
                ],
                "limit": [
                    "type": "integer", "minimum": 1, "maximum": 200,
                    "description": "Most proposals to list (default 30).",
                ],
                "page": ["type": "integer", "minimum": 1, "description": "Which part of a long proposal (default 1)."],
            ],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    static let checkTool: JSON = [
        "name": "check_apple_api",
        "title": "Check Apple API availability and deprecation",
        "description": """
            Verify up to 20 API symbols in one call before relying on them: for each, its declaration, the \
            platforms and OS versions it is available on, and whether it is deprecated or in beta and what \
            replaces it, read live from its documentation page. Pass the project's deployment targets to be told \
            which symbols need an availability check and which can't be used. Much shorter than reading each \
            page; use read_apple_doc when you need a symbol's discussion.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "symbols": [
                    "type": "array", "items": ["type": "string"], "minItems": 1, "maxItems": 20,
                    "description": """
                        Symbol names, with their type when they are members: "NavigationStack", \
                        "NSStatusItem.button", "View.onChange(of:initial:_:)". Or documentation paths or URLs, like \
                        "swiftui/navigationstack". A member without its argument labels lists its overloads.
                        """,
                ],
                "targets": [
                    "type": "array", "items": ["type": "string"],
                    "description":
                        "The project's deployment targets, like [\"iOS 17.0\", \"macOS 14.0\"]. Without them, the verdict covers deprecation and beta status only.",
                ],
                "scopes": [
                    "type": "array", "items": ["type": "string"],
                    "description": """
                        The frameworks to look names up in, as in search_apple_docs ("storekit", "mapkit", …). \
                        Default: swift, foundation, swiftui, appkit, uikit.
                        """,
                ],
                "page": ["type": "integer", "minimum": 1, "description": "Which part of a long answer (default 1)."],
            ],
            "required": ["symbols"],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    public static let definitions: [JSON] = [
        searchTool, readTool, checkTool, technologiesTool, videosTool, videoTool, evolutionTool,
    ]

    // MARK: Calls

    /// Runs a tool. Returns nil for a name that isn't one of these tools.
    public func call(_ name: String, _ arguments: [String: JSON]) async -> ToolOutput? {
        do {
            switch name {
            case "search_apple_docs": return try await search(arguments)
            case "read_apple_doc": return try await read(arguments)
            case "check_apple_api": return try await check(arguments)
            case "list_apple_technologies": return try await technologies(arguments)
            case "list_wwdc_videos": return try await videos(arguments)
            case "read_wwdc_video": return try await video(arguments)
            case "swift_evolution": return try await evolution(arguments)
            default: return nil
            }
        } catch {
            return ToolOutput(text: Self.describe(error), isError: true)
        }
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case let error as ToolError: error.message
        case let error as FetchError: error.description
        default: error.localizedDescription
        }
    }

    func search(_ arguments: [String: JSON]) async throws -> ToolOutput {
        let query = (arguments["query"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw ToolError("query is required.") }
        let limit = min(max(arguments["limit"]?.int ?? 20, 1), 100)
        let requested = (arguments["scopes"]?.strings ?? [])
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        var scopes: [String] = []
        for scope in (requested.isEmpty ? defaultScopes : requested) + ["technologies"] where !scopes.contains(scope) {
            scopes.append(scope)
        }

        let indexes = self.indexes
        var loaded: [String: LoadedScope] = [:]
        var problems: [String] = []
        await withTaskGroup(of: ScopeOutcome.self) { group in
            for scope in scopes {
                group.addTask {
                    do {
                        return ScopeOutcome(scope: scope, loaded: try await indexes.load(scope), problem: nil)
                    } catch {
                        return ScopeOutcome(scope: scope, loaded: nil, problem: Self.describe(error))
                    }
                }
            }
            for await outcome in group {
                if let value = outcome.loaded { loaded[outcome.scope] = value }
                if let problem = outcome.problem { problems.append("\(outcome.scope): \(problem)") }
            }
        }
        let searched = scopes.compactMap { loaded[$0] }
        var names = searched.map(\.scope).filter { $0 != "technologies" }
        if names.isEmpty { names = ["Apple's technology list"] }
        let (hits, partial) = Searcher.rank(query, in: searched.flatMap(\.entries), limit: limit)
        let text = Self.searchText(
            query: query, names: names, hits: hits, partial: partial, freshness: searched.map(\.freshness),
            problems: problems)
        return ToolOutput(text: text, isError: searched.isEmpty)
    }

    static func searchText(
        query: String, names: [String], hits: [IndexEntry], partial: Bool, freshness: [String], problems: [String]
    ) -> String {
        let scopes = names.joined(separator: ", ")
        var lines: [String] = []
        if hits.isEmpty {
            lines.append(
                "No titles match \"\(query)\" in \(scopes). Search matches titles, not full text: try the type or "
                    + "member name, a shorter query, or other scopes (list_apple_technologies gives framework ids; "
                    + "\"hig\" searches the Human Interface Guidelines).")
        } else {
            lines.append(
                partial
                    ? "No title in \(scopes) has every word of \"\(query)\". These have the most of them:"
                    : "Titles matching \"\(query)\" in \(scopes):")
            for (offset, hit) in hits.enumerated() {
                var line = "\(offset + 1). \(hit.title) · \(Searcher.kindName(hit.kind))"
                if let parent = hit.parent { line += " · in \(parent)" }
                if hit.deprecated { line += " · deprecated" }
                if hit.beta { line += " · beta" }
                lines.append(line + "\n   " + hit.url)
            }
        }
        lines.append("")
        lines.append("Indexes, re-checked with their source just now: " + freshness.joined(separator: "; "))
        if !problems.isEmpty { lines.append("Not searched: " + problems.joined(separator: "; ")) }
        return lines.joined(separator: "\n")
    }

    func read(_ arguments: [String: JSON]) async throws -> ToolOutput {
        guard let input = arguments["url"]?.string, !input.isEmpty else {
            throw ToolError(
                "url is required: a developer.apple.com, docs.swift.org or swift.org URL, or a path like appkit/nsstatusitem.")
        }
        let page = max(arguments["page"]?.int ?? 1, 1)
        switch try DocResolver.resolve(input) {
        case .docc(let target):
            let data: Data
            do {
                data = try await fetcher.fetch(target.dataURL)
            } catch FetchError.status(404, _) where target.webURL.host() != "developer.apple.com" {
                // swift.org pages outside its DocC sites are plain HTML.
                return try await readHTML(target.webURL, page: page)
            } catch FetchError.status(404, _) {
                throw ToolError(
                    "No documentation page at \(target.webURL.absoluteString). search_apple_docs finds the right path.")
            }
            let renderer = DocCRenderer(node: try JSON(parsing: data), siteRoot: target.siteRoot)
            return try paged(renderer.render(), source: target.webURL, page: page)
        case .video(let url):
            return try await readVideo(url, page: page)
        case .html(let url):
            return try await readHTML(url, page: page)
        }
    }

    func readHTML(_ url: URL, page: Int) async throws -> ToolOutput {
        let html = String(decoding: try await fetcher.fetch(url), as: UTF8.self)
        let document = HTMLText.document(from: html, baseURL: url)
        guard document.body.count > 200 else {
            throw ToolError("\(url.absoluteString) has no readable text; the page may be built by JavaScript.")
        }
        return try paged("# \(document.title)\n\n\(document.body)", source: url, page: page)
    }

    // MARK: Checking symbols

    static let checkLimit = 20
    /// How many same-named pages one symbol is answered with, such as a method's overloads.
    static let candidateLimit = 4
    /// Scopes whose pages are books and guidelines, not API symbols.
    static let proseScopes: Set<String> = ["hig", "swift-book", "swift-migration", "swiftpm", "technologies"]

    /// One symbol the caller asked about, and the documentation pages it resolved to.
    struct CheckRequest {
        let symbol: String
        var pages: [DocCPage] = []
        /// Why there are no pages, or what to know about the ones there are.
        var note: String?
    }

    /// One page's JSON, or why it couldn't be had. A struct rather than a tuple: see `ScopeOutcome`.
    struct CheckedPage: Sendable {
        let address: URL
        let node: JSON?
        let problem: String?
    }

    func check(_ arguments: [String: JSON]) async throws -> ToolOutput {
        var symbols = arguments["symbols"]?.strings ?? []
        if symbols.isEmpty, let one = arguments["symbols"]?.string {
            symbols = one.split(separator: ",").map(String.init)
        }
        let padding = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "`"))
        symbols = symbols.map { $0.trimmingCharacters(in: padding) }.filter { !$0.isEmpty }
        guard !symbols.isEmpty else {
            throw ToolError(
                "symbols is required: names like \"NavigationStack\" or \"NSStatusItem.button\", or documentation "
                    + "paths like \"swiftui/navigationstack\".")
        }
        guard symbols.count <= Self.checkLimit else {
            throw ToolError("Check at most \(Self.checkLimit) symbols in one call; this one has \(symbols.count).")
        }
        let targets = try Availability.targets(from: arguments["targets"])
        let page = max(arguments["page"]?.int ?? 1, 1)

        // Names are looked up in the documentation indexes; paths and URLs need none.
        var entries: [IndexEntry] = []
        var freshness: [String] = []
        var problems: [String] = []
        var scopes: [String] = []
        if symbols.contains(where: { !SymbolResolver.isAddress($0) }) {
            let requested = (arguments["scopes"]?.strings ?? [])
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
            for scope in requested.isEmpty ? defaultScopes : requested
            where !scopes.contains(scope) && !Self.proseScopes.contains(scope) {
                scopes.append(scope)
            }
            let indexes = self.indexes
            var loaded: [String: LoadedScope] = [:]
            await withTaskGroup(of: ScopeOutcome.self) { group in
                for scope in scopes {
                    group.addTask {
                        do {
                            return ScopeOutcome(scope: scope, loaded: try await indexes.load(scope), problem: nil)
                        } catch {
                            return ScopeOutcome(scope: scope, loaded: nil, problem: Self.describe(error))
                        }
                    }
                }
                for await outcome in group {
                    if let value = outcome.loaded { loaded[outcome.scope] = value }
                    if let problem = outcome.problem { problems.append("\(outcome.scope): \(problem)") }
                }
            }
            for scope in scopes {
                guard let value = loaded[scope] else { continue }
                entries.append(contentsOf: value.entries)
                freshness.append(value.freshness)
            }
        }

        var requests: [CheckRequest] = []
        for symbol in symbols {
            var request = CheckRequest(symbol: symbol)
            if SymbolResolver.isAddress(symbol) {
                do {
                    if case .docc(let target) = try DocResolver.resolve(symbol) {
                        request.pages = [target]
                    } else {
                        request.note = "Not an API reference page. read_apple_doc reads it."
                    }
                } catch {
                    request.note = Self.describe(error)
                }
            } else {
                let match = SymbolResolver.candidates(for: symbol, in: entries, limit: Self.candidateLimit)
                request.pages = match.entries.compactMap { entry in
                    if case .docc(let target)? = try? DocResolver.resolve(entry.url) { return target }
                    return nil
                }
                if request.pages.isEmpty {
                    request.note =
                        freshness.isEmpty
                        ? "Couldn't be looked up: no documentation index could be loaded."
                        : "No symbol with this name in \(scopes.joined(separator: ", ")). Check the spelling, give a "
                            + "member with its type (\"Type.member\"), pass scopes with its framework's id, or find "
                            + "it with search_apple_docs."
                } else if match.closest {
                    request.note = "No page has exactly these argument labels. These have the same name:"
                } else if match.total > request.pages.count {
                    request.note =
                        "\(match.total) pages have this name; these are the first \(request.pages.count). Give its "
                        + "type (\"Type.member\") or its argument labels to get the one you mean."
                }
            }
            requests.append(request)
        }

        var addresses: [URL] = []
        for target in requests.flatMap(\.pages) where !addresses.contains(target.dataURL) {
            addresses.append(target.dataURL)
        }
        let fetcher = self.fetcher
        var fetched: [URL: CheckedPage] = [:]
        await withTaskGroup(of: CheckedPage.self) { group in
            for address in addresses {
                group.addTask {
                    do {
                        let node = try JSON(parsing: try await fetcher.fetch(address))
                        return CheckedPage(address: address, node: node, problem: nil)
                    } catch FetchError.status(404, _) {
                        return CheckedPage(
                            address: address, node: nil, problem: "No documentation page at this address.")
                    } catch {
                        return CheckedPage(address: address, node: nil, problem: Self.describe(error))
                    }
                }
            }
            for await result in group { fetched[result.address] = result }
        }

        var headlines: [String] = []
        var sections: [String] = []
        for request in requests {
            var blocks: [String] = []
            for target in request.pages {
                guard let node = fetched[target.dataURL]?.node else {
                    headlines.append("NOT FOUND")
                    blocks.append(
                        "NOT FOUND\n\(target.webURL.absoluteString)\n"
                            + (fetched[target.dataURL]?.problem ?? "The page couldn't be read."))
                    continue
                }
                let summary = APICheck.summary(
                    of: node, webURL: target.webURL.absoluteString, siteRoot: target.siteRoot, targets: targets)
                headlines.append(summary.assessment.headline)
                blocks.append("\(summary.title) — \(summary.assessment.headline)\n\(summary.body)")
            }
            if blocks.isEmpty {
                headlines.append("NOT FOUND")
                sections.append("## `\(request.symbol)` — NOT FOUND\n" + (request.note ?? ""))
            } else if blocks.count == 1, request.note == nil {
                // One page: its own title leads, and the name asked for follows when it is spelled differently.
                let asked = blocks[0].hasPrefix(request.symbol + " — ") ? "" : " (asked as `\(request.symbol)`)"
                let end = blocks[0].firstIndex(of: "\n") ?? blocks[0].endIndex
                sections.append("## " + blocks[0][..<end] + asked + blocks[0][end...])
            } else {
                let count = blocks.count == 1 ? "1 page" : "\(blocks.count) pages"
                let parts = ["## `\(request.symbol)` — \(count)"] + [request.note].compactMap { $0 }
                sections.append((parts + blocks.map { "### " + $0 }).joined(separator: "\n\n"))
            }
        }

        var header = "Checked \(symbols.count == 1 ? "1 symbol" : "\(symbols.count) symbols")"
        header +=
            targets.isEmpty
            ? ", with no deployment targets given" : " against " + targets.map(\.text).joined(separator: ", ")
        header += " · fetched live \(Date().formatted(.iso8601))"
        var parts = [header + "\nResult: " + APICheck.tally(headlines)] + sections
        if !freshness.isEmpty {
            parts.append(
                "Names looked up in the indexes, re-checked with their source just now: "
                    + freshness.joined(separator: "; "))
        }
        if !problems.isEmpty { parts.append("Not searched: " + problems.joined(separator: "; ")) }

        let pages = Pager.pages(parts.joined(separator: "\n\n"))
        guard page <= pages.count else {
            throw ToolError("This answer has \(pages.count) part(s); there is no part \(page).")
        }
        var text = pages[page - 1]
        if pages.count > 1 {
            text += "\n\n(Part \(page) of \(pages.count)"
                + (page < pages.count ? ": call again with page \(page + 1) for more.)" : ".)")
        }
        return ToolOutput(text: text, isError: headlines.allSatisfy { $0 == "NOT FOUND" })
    }

    func technologies(_ arguments: [String: JSON]) async throws -> ToolOutput {
        let filter = Searcher.normalized(arguments["filter"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let (list, stored) = try await indexes.technologies()
        let matching =
            filter.isEmpty
            ? list
            : list.filter {
                Searcher.normalized(([$0.title, $0.id, $0.summary] + $0.tags).joined(separator: " ")).contains(filter)
            }
        guard !matching.isEmpty else { throw ToolError("No technology matches \"\(filter)\".") }
        var lines = [
            "\(matching.count) of \(list.count) technologies in \(Freshness.describe(stored, name: "Apple's technology list"))."
        ]
        if filter.isEmpty { lines.append("Pass filter to see summaries.") }
        var group = ""
        for technology in matching {
            if technology.group != group {
                group = technology.group
                lines.append("\n## \(group)")
            }
            var line = "- \(technology.title)"
            line += technology.id.isEmpty ? " — \(technology.url)" : " — `\(technology.id)`"
            if !filter.isEmpty, !technology.summary.isEmpty { line += ": \(technology.summary)" }
            lines.append(line)
        }
        return try paged(lines.joined(separator: "\n"), source: DocsIndexes.technologiesURL, page: 1)
    }

    func videos(_ arguments: [String: JSON]) async throws -> ToolOutput {
        let event = (arguments["event"]?.string ?? WWDC.latestEvent()).trimmingCharacters(in: .whitespaces).lowercased()
        guard event.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil else {
            throw ToolError("event looks like wwdc2025 or tech-talks.")
        }
        let url = try DocResolver.checked("https://developer.apple.com/videos/\(event)/")
        let html: String
        do {
            html = String(decoding: try await fetcher.fetch(url), as: UTF8.self)
        } catch FetchError.status(404, _) {
            throw ToolError("No video event \"\(event)\" on developer.apple.com/videos.")
        }
        let filter = Searcher.normalized(arguments["filter"]?.string ?? "").trimmingCharacters(in: .whitespaces)
        let listings = WWDC.listings(in: html, event: event).filter {
            filter.isEmpty || Searcher.normalized($0.title + " " + $0.category).contains(filter)
        }
        guard !listings.isEmpty else {
            throw ToolError(filter.isEmpty ? "No videos found on \(url.absoluteString)." : "No \(event) video matches \"\(filter)\".")
        }
        let lines = listings.map { "- \($0.title) · \($0.category) · \($0.duration)\n  \($0.url)" }
        let count = listings.count == 1 ? "1 video" : "\(listings.count) videos"
        return try paged("\(count) from \(event):\n\n" + lines.joined(separator: "\n"), source: url, page: 1)
    }

    func video(_ arguments: [String: JSON]) async throws -> ToolOutput {
        let url = try WWDC.videoURL(arguments["video"]?.string ?? "")
        return try await readVideo(url, page: max(arguments["page"]?.int ?? 1, 1))
    }

    func readVideo(_ url: URL, page: Int) async throws -> ToolOutput {
        let html: String
        do {
            html = String(decoding: try await fetcher.fetch(url), as: UTF8.self)
        } catch FetchError.status(404, _) {
            throw ToolError("No video at \(url.absoluteString).")
        }
        let video = WWDC.video(in: html, url: url)
        guard !video.title.isEmpty else { throw ToolError("\(url.absoluteString) isn't a video page.") }
        var parts = ["# \(video.title)", video.details]
        if !video.code.isEmpty { parts.append("## Code shown in the session\n\n" + video.code) }
        if !video.chapterSummaries.isEmpty { parts.append("## Chapter summaries\n\n" + video.chapterSummaries) }
        parts.append(
            video.transcript.isEmpty
                ? "This video has no transcript on developer.apple.com."
                : "## Transcript\n\n" + video.transcript.joined(separator: "\n\n"))
        return try paged(parts.filter { !$0.isEmpty }.joined(separator: "\n\n"), source: url, page: page)
    }

    func evolution(_ arguments: [String: JSON]) async throws -> ToolOutput {
        let stored = try await fetcher.fetchRevalidated(Evolution.feedURL)
        let proposals = Evolution.proposals(in: try JSON(parsing: stored.data))
        let feed = Freshness.describe(stored, name: "swift.org's Swift Evolution feed")

        if let wanted = arguments["id"]?.string, !wanted.trimmingCharacters(in: .whitespaces).isEmpty {
            let id = Evolution.normalizedID(wanted)
            guard let proposal = proposals.first(where: { $0.id.uppercased() == id }) else {
                throw ToolError("No proposal \(id) in \(feed).")
            }
            guard let source = proposal.markdownURL else { throw ToolError("\(id) has no readable proposal file.") }
            let text = String(decoding: try await fetcher.fetch(source), as: UTF8.self)
            let header = "Status from \(feed): \(proposal.status)"
            return try paged(header + "\n\n" + text, source: URL(string: proposal.webURL) ?? source, page: max(arguments["page"]?.int ?? 1, 1))
        }

        let words = Searcher.normalized(arguments["query"]?.string ?? "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let state = (arguments["status"]?.string ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        let limit = min(max(arguments["limit"]?.int ?? 30, 1), 200)
        let matching = proposals.filter { proposal in
            let text = Searcher.normalized("\(proposal.id) \(proposal.title) \(proposal.summary)")
            return words.allSatisfy { text.contains($0) } && (state.isEmpty || proposal.state.lowercased().contains(state))
        }.sorted(by: Evolution.newestFirst)
        guard !matching.isEmpty else { throw ToolError("No proposal matches in \(feed).") }
        var lines = ["\(matching.count) proposal(s) from \(feed), newest first:"]
        for proposal in matching.prefix(limit) {
            lines.append("- \(proposal.id) · \(proposal.title) — \(proposal.status)")
        }
        if matching.count > limit { lines.append("(\(matching.count - limit) more: narrow the query or raise limit.)") }
        lines.append("Read one in full with id.")
        return try paged(lines.joined(separator: "\n"), source: Evolution.feedURL, page: 1)
    }

    // MARK: Output

    func paged(_ body: String, source: URL, page: Int) throws -> ToolOutput {
        let pages = Pager.pages(body)
        guard page <= pages.count else {
            throw ToolError("\(source.absoluteString) has \(pages.count) part(s); there is no part \(page).")
        }
        var header = "Source: \(source.absoluteString) · fetched live \(Date().formatted(.iso8601))"
        if pages.count > 1 { header += " · part \(page) of \(pages.count)" }
        var text = header + "\n\n" + pages[page - 1]
        if page < pages.count { text += "\n\n(Part \(page) of \(pages.count): call again with page \(page + 1) for more.)" }
        return ToolOutput(text: text, isError: false)
    }
}
