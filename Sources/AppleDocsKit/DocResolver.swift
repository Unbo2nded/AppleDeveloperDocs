import Foundation

/// A DocC page: the JSON the documentation website renders, and the address people open.
public struct DocCPage: Sendable, Equatable {
    public let dataURL: URL
    public let webURL: URL
    /// What the page's site-relative links (`/documentation/…`) are relative to.
    public let siteRoot: String
}

public enum DocTarget: Sendable, Equatable {
    /// A page built with DocC: Apple's API reference, articles, sample code, release notes,
    /// the Human Interface Guidelines, the Swift book and the swift.org DocC sites.
    case docc(DocCPage)
    /// A developer.apple.com video page.
    case video(URL)
    /// Any other page on an allowed host, read as HTML.
    case html(URL)
}

/// Turns what an agent passes — a URL, a site path or a bare `framework/symbol` path — into a page to fetch.
public enum DocResolver {
    public static func resolve(_ input: String) throws -> DocTarget {
        var text = input.trimmingCharacters(
            in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>`\"'")))
        guard !text.isEmpty else { throw FetchError.invalid(input) }

        if text.hasPrefix("doc://") {
            if text.hasPrefix("doc://org.swift.tspl/"), let range = text.range(of: "/documentation/") {
                return try resolve("https://docs.swift.org/swift-book" + text[range.lowerBound...])
            }
            if text.hasPrefix("doc://com.apple.") {
                for marker in ["/documentation/", "/design/", "/tutorials/"] {
                    if let range = text.range(of: marker) {
                        return try resolve("https://developer.apple.com" + text[range.lowerBound...])
                    }
                }
            }
            throw FetchError.invalid(input)
        }

        if text.lowercased().hasPrefix("http://") { text = "https://" + text.dropFirst("http://".count) }
        if !text.lowercased().hasPrefix("https://") {
            let lowered = text.lowercased()
            let bareHosts = ["developer.apple.com/", "docs.swift.org/", "www.swift.org/", "swift.org/"]
            if bareHosts.contains(where: { lowered.hasPrefix($0) }) { return try resolve("https://" + text) }
            var path = text.hasPrefix("/") ? text : "/" + text
            if path.lowercased().hasPrefix("/swift-book") { return try resolve("https://docs.swift.org" + path) }
            let applePrefixes = ["/documentation", "/design/", "/tutorials/", "/videos/"]
            if !applePrefixes.contains(where: { path.lowercased().hasPrefix($0) }) {
                path = "/documentation" + path
            }
            return try resolve("https://developer.apple.com" + path)
        }

        guard let components = URLComponents(string: text), let host = components.host?.lowercased() else {
            throw FetchError.invalid(input)
        }
        let rawPath = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        var path = rawPath
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        let origin = "https://" + host
        let lowered = path.lowercased()

        switch host {
        case "developer.apple.com":
            if lowered.hasPrefix("/tutorials/data/") {
                var pagePath = String(path.dropFirst("/tutorials/data".count))
                if pagePath.lowercased().hasSuffix(".json") { pagePath.removeLast(".json".count) }
                return try docc(siteRoot: origin, dataRoot: origin + "/tutorials/data", pagePath: pagePath)
            }
            if lowered.hasPrefix("/documentation") || lowered.hasPrefix("/design/human-interface-guidelines")
                || lowered.hasPrefix("/tutorials/")
            {
                return try docc(siteRoot: origin, dataRoot: origin + "/tutorials/data", pagePath: path)
            }
            if lowered.hasPrefix("/videos/play/") { return .video(try checked(origin + rawPath)) }
            return .html(try checked(origin + rawPath))

        case "docs.swift.org", "www.swift.org", "swift.org":
            if lowered == "/swift-book" { path = "/swift-book/documentation/the-swift-programming-language" }
            let marker =
                path.range(of: "/documentation/", options: .caseInsensitive)
                ?? (path.lowercased().hasSuffix("/documentation")
                    ? path.range(of: "/documentation", options: [.caseInsensitive, .backwards]) : nil)
            if let marker {
                let base = String(path[..<marker.lowerBound])
                return try docc(
                    siteRoot: origin + base, dataRoot: origin + base + "/data",
                    pagePath: String(path[marker.lowerBound...]))
            }
            return .html(try checked(origin + rawPath))

        default:
            throw FetchError.notAllowed(text)
        }
    }

    static func docc(siteRoot: String, dataRoot: String, pagePath: String) throws -> DocTarget {
        // DocC writes every page path in lowercase.
        let page = pagePath.lowercased()
        return .docc(
            DocCPage(
                dataURL: try checked(dataRoot + page + ".json"), webURL: try checked(siteRoot + page),
                siteRoot: siteRoot))
    }

    static func checked(_ string: String) throws -> URL {
        guard let url = URL(string: string) else { throw FetchError.invalid(string) }
        guard AllowedHosts.allows(url) else { throw FetchError.notAllowed(string) }
        return url
    }
}
