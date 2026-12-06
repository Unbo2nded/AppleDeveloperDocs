import Foundation

/// The oldest OS version a project supports on one platform, like "iOS 17.0".
public struct DeploymentTarget: Sendable, Equatable {
    /// The platform as Apple's documentation names it: "iOS", "macOS", "Mac Catalyst", …
    public let platform: String
    public let version: [Int]

    public init(platform: String, version: [Int]) {
        self.platform = platform
        self.version = version
    }

    public var text: String { "\(platform) \(Availability.text(version))" }
}

/// What a documentation page's availability means for a project's deployment targets.
public enum Availability {
    /// The ways people and build settings spell a platform, without spaces or case.
    static let platformNames: [String: String] = [
        "ios": "iOS", "iphoneos": "iOS", "iphone": "iOS",
        "ipados": "iPadOS", "ipad": "iPadOS",
        "macos": "macOS", "macosx": "macOS", "osx": "macOS", "mac": "macOS",
        "maccatalyst": "Mac Catalyst", "catalyst": "Mac Catalyst",
        "tvos": "tvOS", "appletvos": "tvOS",
        "watchos": "watchOS",
        "visionos": "visionOS", "xros": "visionOS",
    ]

    /// What `#available` and `@available` call each platform. iPadOS has no name of its own there.
    static let attributeNames: [String: String] = ["Mac Catalyst": "macCatalyst", "iPadOS": "iOS"]

    public enum Flag: Int, Sendable, Comparable, CaseIterable {
        case unavailable, needsGuard, deprecated, beta

        public static func < (lhs: Flag, rhs: Flag) -> Bool { lhs.rawValue < rhs.rawValue }

        var headline: String {
            switch self {
            case .unavailable: "NOT AVAILABLE"
            case .needsGuard: "NEEDS AN AVAILABILITY CHECK"
            case .deprecated: "DEPRECATED"
            case .beta: "BETA"
            }
        }
    }

    public struct Assessment: Sendable, Equatable {
        public let flags: Set<Flag>
        /// One line per deployment target, or per finding when no targets were given.
        public let notes: [String]
        /// False for pages that say nothing about availability, such as articles.
        public let known: Bool

        public var headline: String {
            guard known else { return "NO AVAILABILITY INFORMATION" }
            return flags.isEmpty ? "OK" : flags.sorted().map(\.headline).joined(separator: " · ")
        }
    }

    /// "17", "17.0" and "10_15" as numbers; nil for text with no version in it.
    public static func version(_ text: String) -> [Int]? {
        guard let match = text.range(of: "[0-9]+(?:[._][0-9]+)*", options: .regularExpression) else { return nil }
        let parts = text[match].split(whereSeparator: { $0 == "." || $0 == "_" }).compactMap { Int($0) }
        return parts.isEmpty ? nil : parts
    }

    public static func text(_ version: [Int]) -> String {
        (version.count == 1 ? version + [0] : version).map(String.init).joined(separator: ".")
    }

    static func isOlder(_ lhs: [Int], than rhs: [Int]) -> Bool {
        for index in 0..<max(lhs.count, rhs.count) {
            let (left, right) = (index < lhs.count ? lhs[index] : 0, index < rhs.count ? rhs[index] : 0)
            if left != right { return left < right }
        }
        return false
    }

    /// One target from text like "iOS 17.0", "macOS 14", "watchos10.2" or `.macOS(.v14)`.
    public static func target(_ text: String) -> DeploymentTarget? {
        guard let letters = text.range(of: "[A-Za-z][A-Za-z ]*", options: .regularExpression),
            let version = version(String(text[letters.upperBound...]))
        else { return nil }
        let key = text[letters].lowercased().filter { $0 != " " }
        // In "macOS v14" the letters run on into the version's "v".
        guard let platform = platformNames[key] ?? platformNames[String(key.dropLast(key.hasSuffix("v") ? 1 : 0))]
        else { return nil }
        return DeploymentTarget(platform: platform, version: version)
    }

    /// The `targets` argument: a list of strings, one string with commas, or an object of platform to version.
    public static func targets(from argument: JSON?) throws -> [DeploymentTarget] {
        var texts: [String] = []
        switch argument {
        case .none, .some(.null): return []
        case .some(.string(let text)): texts = text.split(whereSeparator: { $0 == "," || $0 == ";" }).map(String.init)
        case .some(.array(let items)): texts = items.compactMap(\.string)
        case .some(.object(let object)):
            texts = object.keys.sorted().map { key in
                let value = object[key]
                return key + " " + (value?.string ?? value?.int.map(String.init) ?? "")
            }
        default: break
        }
        var targets: [DeploymentTarget] = []
        for text in texts where !text.allSatisfy(\.isWhitespace) {
            guard let target = target(text) else {
                throw ToolError(
                    "\"\(text.trimmingCharacters(in: .whitespaces))\" is not a deployment target. Give targets like "
                        + "[\"iOS 17.0\", \"macOS 14.0\"]: iOS, iPadOS, macOS, Mac Catalyst, tvOS, watchOS or "
                        + "visionOS, then the oldest version the project supports.")
            }
            if !targets.contains(where: { $0.platform == target.platform }) { targets.append(target) }
        }
        return targets
    }

    /// Compares a page's `metadata.platforms` with the deployment targets. Without targets, it reports
    /// deprecation and beta status on any platform.
    public static func assess(platforms: [JSON], targets: [DeploymentTarget]) -> Assessment {
        guard !platforms.isEmpty else {
            return Assessment(flags: [], notes: ["This page gives no platform availability."], known: false)
        }
        var flags = Set<Flag>()
        var notes: [String] = []
        let listed = platforms.compactMap { $0["name"]?.string }

        if targets.isEmpty {
            let deprecated = platforms.filter(isDeprecated)
            if !deprecated.isEmpty {
                flags.insert(.deprecated)
                let places = deprecated.compactMap { platform -> String? in
                    guard let name = platform["name"]?.string else { return nil }
                    return platform["deprecatedAt"]?.string.map { "\(name) \($0)" } ?? name
                }
                notes.append("Deprecated in " + places.joined(separator: ", ") + advice(deprecated[0]))
            }
            if platforms.contains(where: { $0["beta"]?.bool == true }) {
                flags.insert(.beta)
                notes.append("In beta: the API can still change before release.")
            }
            return Assessment(flags: flags, notes: notes, known: true)
        }

        for target in targets {
            let entry =
                platforms.first { $0["name"]?.string == target.platform }
                // Pages that don't list iPadOS on its own mean iOS to cover it.
                ?? (target.platform == "iPadOS" ? platforms.first { $0["name"]?.string == "iOS" } : nil)
            guard let entry, entry["unavailable"]?.bool != true else {
                flags.insert(.unavailable)
                notes.append("\(target.platform): not available. The page lists \(listed.joined(separator: ", ")).")
                continue
            }
            var findings: [String] = []
            let introduced = entry["introducedAt"]?.string
            if let introduced, let since = version(introduced), isOlder(target.version, than: since) {
                flags.insert(.needsGuard)
                let name = attributeNames[target.platform] ?? target.platform
                findings.append(
                    "introduced in \(introduced), after the deployment target \(text(target.version)). Call it only "
                        + "inside `if #available(\(name) \(introduced), *)`, or mark the caller "
                        + "`@available(\(name) \(introduced), *)`")
            }
            if isDeprecated(entry) {
                flags.insert(.deprecated)
                findings.append(
                    "deprecated" + (entry["deprecatedAt"]?.string.map { " in \($0)" } ?? "") + advice(entry))
            }
            if entry["beta"]?.bool == true {
                flags.insert(.beta)
                findings.append("in beta")
            }
            if findings.isEmpty { findings.append("available" + (introduced.map { " since \($0)" } ?? "")) }
            notes.append("\(target.text): " + findings.joined(separator: "; ") + ".")
        }
        return Assessment(flags: flags, notes: notes, known: true)
    }

    static func isDeprecated(_ platform: JSON) -> Bool {
        platform["deprecatedAt"]?.string != nil || platform["deprecated"]?.bool == true
    }

    /// What the page says to use instead, when it does.
    static func advice(_ platform: JSON) -> String {
        var parts: [String] = []
        if let renamed = platform["renamed"]?.string, !renamed.isEmpty { parts.append("renamed to `\(renamed)`") }
        if let message = platform["message"]?.string, !message.isEmpty { parts.append(message) }
        return parts.isEmpty ? "" : " (" + parts.joined(separator: "; ") + ")"
    }
}

/// Finds the documentation pages a symbol name refers to, by the shape of their addresses: the index's
/// parent titles are often topic groups ("Deprecated modifiers"), but a member's path always ends with
/// its type and its own name.
public enum SymbolResolver {
    /// Whether the input is a URL or documentation path rather than a symbol name.
    public static func isAddress(_ input: String) -> Bool {
        let lowered = input.lowercased()
        if lowered.hasPrefix("https://") || lowered.hasPrefix("http://") || lowered.hasPrefix("doc://") { return true }
        return input.hasPrefix("/") || input.range(of: "^[A-Za-z0-9_-]+/", options: .regularExpression) != nil
    }

    /// "NSStatusItem.button" → ["NSStatusItem", "button"]; "View.onChange(of:initial:_:)" → ["View",
    /// "onChange(of:initial:_:)"]. Generic arguments are dropped, and dots inside an argument list don't split.
    public static func components(of name: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var (parentheses, angles) = (0, 0)
        for character in name.trimmingCharacters(in: .whitespacesAndNewlines) {
            switch character {
            case "(": parentheses += 1
            case ")": parentheses = max(parentheses - 1, 0)
            // "Array<Element>" opens generic arguments; "<" at the start of a name is the operator.
            case "<" where parentheses == 0 && (current.last.map { $0.isLetter || $0.isNumber } ?? false):
                angles += 1
                continue
            case ">" where angles > 0 && parentheses == 0:
                angles -= 1
                continue
            case "." where parentheses == 0 && angles == 0:
                if !current.isEmpty { parts.append(current) }
                current = ""
                continue
            default: break
            }
            if angles == 0 || parentheses > 0 { current.append(character) }
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    /// The parts of a documentation path after `/documentation/`, lowercase as DocC writes them, without
    /// the suffixes DocC adds to tell same-named pages apart ("-swift.struct", "-5c3b2").
    public static func pathComponents(of url: String) -> [String] {
        guard let marker = url.range(of: "/documentation/") else { return [] }
        let disambiguation = "(?<=[A-Za-z0-9_)])-(?:(?:swift|c|occ)\\.[a-z.]+|[0-9a-z]{4,6})$"
        return url[marker.upperBound...].split(separator: "/").map { part in
            var text = String(part)
            if let suffix = text.range(of: disambiguation, options: .regularExpression) { text.removeSubrange(suffix) }
            return text
        }
    }

    /// A symbol's own name with its case, from its index title: "var button: NSStatusBarButton?" → "button",
    /// "NSStatusItem.Behavior" → "Behavior".
    public static func name(of entry: IndexEntry) -> String {
        let words = entry.title.split(separator: " ")
        guard let word = words.first(where: { !IndexEntry.declarationWords.contains(Substring($0.lowercased())) })
        else { return entry.title }
        let end = word.firstIndex(where: { "(:<".contains($0) }) ?? word.endIndex
        let name = word[..<end].isEmpty ? word : word[..<end]
        return String(name.split(separator: ".").last ?? name)
    }

    public struct Match: Sendable {
        public let entries: [IndexEntry]
        /// The name had an argument list no page has; these are the same-named pages instead.
        public let closest: Bool
        /// How many pages matched before the limit was applied.
        public let total: Int
    }

    /// The symbol pages `name` can mean, best first. A name without its type can mean many pages.
    public static func candidates(for name: String, in entries: [IndexEntry], limit: Int) -> Match {
        let parts = components(of: name)
        guard let last = parts.last else { return Match(entries: [], closest: false, total: 0) }
        let wanted = parts.map { $0.lowercased() }
        let signed = last.contains("(")
        let base = String(last[..<(last.firstIndex(of: "(") ?? last.endIndex)])

        var exact: [IndexEntry] = []
        var sameName: [IndexEntry] = []
        var seen = Set<String>()
        let start = Array(base.lowercased().utf8)
        for entry in entries where !IndexEntry.proseKinds.contains(entry.kind) {
            // Nearly every entry is ruled out here, by the bytes after its address's last "/", before any
            // of the slower work on its path: an index has tens of thousands of entries.
            let address = entry.url.utf8
            guard let slash = address.lastIndex(of: UInt8(ascii: "/")),
                address[address.index(after: slash)...].starts(with: start)
            else { continue }
            let path = pathComponents(of: entry.url)
            guard path.count >= wanted.count, let pathLast = path.last else { continue }
            guard Array(path.suffix(wanted.count).dropLast()) == Array(wanted.dropLast()) else { continue }
            let pathBase = pathLast[..<(pathLast.firstIndex(of: "(") ?? pathLast.endIndex)]
            guard pathBase == base.lowercased(), seen.insert(entry.url).inserted else { continue }
            if !signed || pathLast == wanted[wanted.count - 1] { exact.append(entry) } else { sameName.append(entry) }
        }
        var found = exact.isEmpty ? sameName : exact
        // Paths are lowercase, so `Image` and `image` look alike there; the index title keeps the case.
        let sameCase = found.filter { self.name(of: $0) == base }
        if !sameCase.isEmpty { found = sameCase }
        if parts.count == 1 {
            // A bare name most often means the type, not a member that shares its spelling.
            found =
                found.filter { Searcher.typeKinds.contains($0.kind) }
                + found.filter { !Searcher.typeKinds.contains($0.kind) }
        }
        return Match(
            entries: Array(found.prefix(limit)), closest: exact.isEmpty && !found.isEmpty && signed, total: found.count)
    }
}

/// The short answer `check_apple_api` gives for one documentation page: what it is, where it runs,
/// whether it is deprecated, and how it is declared — not the page's discussion or topics.
public enum APICheck {
    static let declarationLimit = 900
    static let proseLimit = 500

    public struct Summary: Sendable {
        public let title: String
        public let assessment: Availability.Assessment
        /// What kind of symbol it is and where it belongs, its address, availability, deprecation,
        /// declaration and abstract, then one line per deployment target.
        public let body: String
    }

    public static func summary(
        of node: JSON, webURL: String, siteRoot: String, targets: [DeploymentTarget]
    ) -> Summary {
        let renderer = DocCRenderer(node: node, siteRoot: siteRoot)
        let assessment = Availability.assess(platforms: node["metadata"]?["platforms"]?.items ?? [], targets: targets)
        var lines: [String] = []
        if let line = renderer.summaryLine() { lines.append(line) }
        lines.append(webURL)
        if let line = renderer.availabilityLine() { lines.append(line) }
        if let deprecation = node["deprecationSummary"]?.array, !deprecation.isEmpty {
            let advice = renderer.blocks(deprecation).replacingOccurrences(of: "\n", with: " ")
            lines.append("Deprecated: " + clipped(advice, to: proseLimit))
        }
        let declaration = declaration(in: node)
        if !declaration.isEmpty { lines.append(declaration) }
        let abstract = renderer.inline(node["abstract"]?.items ?? [])
        if !abstract.isEmpty { lines.append(clipped(abstract, to: proseLimit)) }
        lines.append(contentsOf: assessment.notes.map { "- " + $0 })
        return Summary(title: renderer.title, assessment: assessment, body: lines.joined(separator: "\n"))
    }

    /// The page's declarations as code, Swift first.
    static func declaration(in node: JSON) -> String {
        let declarations = (node["primaryContentSections"]?.items ?? [])
            .first { $0["kind"]?.string == "declarations" }?["declarations"]?.items ?? []
        let code = declarations.map { declaration in
            (declaration["tokens"]?.items ?? []).compactMap { $0["text"]?.string }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        guard !code.isEmpty else { return "" }
        let languages = declarations.first?["languages"]?.strings ?? []
        let syntax = languages.isEmpty || languages.contains("swift") ? "swift" : "objc"
        return "```\(syntax)\n" + clipped(code.joined(separator: "\n"), to: declarationLimit) + "\n```"
    }

    static func clipped(_ text: String, to limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit)) + "…" : text
    }

    /// The tally that opens a report: "2 OK, 1 deprecated".
    static func tally(_ headlines: [String]) -> String {
        var counts: [(String, Int)] = []
        for headline in headlines {
            if let index = counts.firstIndex(where: { $0.0 == headline }) {
                counts[index].1 += 1
            } else {
                counts.append((headline, 1))
            }
        }
        return counts.map { "\($0.1) \($0.0 == "OK" ? "OK" : $0.0.lowercased())" }.joined(separator: ", ")
    }
}
