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
        reflects what they publish today rather than what you remember. Check it before writing or reviewing \
        code that depends on an API's exact declaration, availability, deprecation or behavior, a Human \
        Interface Guidelines rule, a Swift language rule or a Swift Evolution proposal.

        Typical use: search_apple_docs for a symbol or article title, then read_apple_doc on a result's URL. \
        Links inside a page can be passed straight back to read_apple_doc. Search matches titles in the \
        documentation indexes, not full text: search for the type or member name, or read a framework's page \
        and follow its Topics. Each result starts with the URL it came from and when it was fetched.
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

    public static let definitions: [JSON] = [
        searchTool, readTool, technologiesTool, videosTool, videoTool, evolutionTool,
    ]

    // MARK: Calls

    /// Runs a tool. Returns nil for a name that isn't one of these tools.
    public func call(_ name: String, _ arguments: [String: JSON]) async -> ToolOutput? {
        do {
            switch name {
            case "search_apple_docs": return try await search(arguments)
            case "read_apple_doc": return try await read(arguments)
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
