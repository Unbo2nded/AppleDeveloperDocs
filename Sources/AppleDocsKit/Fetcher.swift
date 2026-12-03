import Foundation

/// The documentation sources this server reads. Nothing else is fetched, before or after a redirect.
public enum AllowedHosts {
    public static let hosts: Set<String> = [
        "developer.apple.com",  // Apple's documentation, Human Interface Guidelines and videos
        "docs.swift.org",  // The Swift Programming Language and the SwiftPM documentation
        "www.swift.org", "swift.org",  // swift.org's guides and documentation
        "download.swift.org",  // the Swift Evolution status feed swift.org publishes
    ]

    /// Swift Evolution proposals are read from the Swift project's own repository, and only from it.
    public static let evolutionRepository = "/swiftlang/swift-evolution/"

    public static func allows(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
            components.scheme?.lowercased() == "https",
            components.user == nil, components.password == nil, components.port == nil,
            let host = components.host?.lowercased()
        else { return false }
        let segments = components.path.split(separator: "/")
        guard !segments.contains(where: { $0 == ".." || $0 == "." }) else { return false }
        if hosts.contains(host) { return true }
        return host == "raw.githubusercontent.com" && components.path.hasPrefix(evolutionRepository)
    }
}

public enum FetchError: Error, Equatable, CustomStringConvertible {
    case notAllowed(String)
    case status(Int, String)
    case noResponse(String)
    case invalid(String)

    public var description: String {
        switch self {
        case .notAllowed(let address):
            "\(address) is not one of the documentation sources this server reads: "
                + AllowedHosts.hosts.sorted().joined(separator: ", ")
                + ", and the swiftlang/swift-evolution repository."
        case .status(404, let address):
            "Not found: \(address)"
        case .status(let code, let address):
            "HTTP \(code) from \(address)"
        case .noResponse(let address):
            "No HTTP response from \(address)"
        case .invalid(let input):
            "Not a documentation URL or path: \(input)"
        }
    }
}

/// Refuses a redirect that would leave the allowed sources.
final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let url = request.url, AllowedHosts.allows(url) else { return nil }
        return request
    }
}

/// Fetches from the allowed sources. Pages are always fetched live. The large indexes are kept
/// on disk only so that each use can ask the server whether they changed (ETag, Last-Modified).
public final class Fetcher: Sendable {
    public static let userAgent = "apple-docs-mcp/1.0"

    let session: URLSession
    let redirectGuard = RedirectGuard()
    let storeDirectory: URL

    public init(storeDirectory: URL = Fetcher.defaultStoreDirectory) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        configuration.httpAdditionalHeaders = ["User-Agent": Fetcher.userAgent]
        session = URLSession(configuration: configuration)
        self.storeDirectory = storeDirectory
    }

    public static var defaultStoreDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "apple-docs-mcp", directoryHint: .isDirectory)
    }

    /// Fetches `url` live, without storing it.
    public func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await send(URLRequest(url: url))
        guard (200..<300).contains(response.statusCode) else {
            throw FetchError.status(response.statusCode, url.absoluteString)
        }
        return data
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, AllowedHosts.allows(url) else {
            throw FetchError.notAllowed(request.url?.absoluteString ?? "(no URL)")
        }
        let (data, response) = try await session.data(for: request, delegate: redirectGuard)
        guard let http = response as? HTTPURLResponse else {
            throw FetchError.noResponse(url.absoluteString)
        }
        if let final = http.url, !AllowedHosts.allows(final) {
            throw FetchError.notAllowed(final.absoluteString)
        }
        return (data, http)
    }

    /// A body that was checked with its server just now, or, if the network failed, the copy from the last check.
    public struct Stored: Sendable {
        public let data: Data
        public let lastModified: String?
        /// Changes whenever the server's copy changes.
        public let version: String
        /// The network failed, so this is the copy from the last successful check.
        public let offline: Bool
    }

    /// Fetches `url`, asking the server to answer "not modified" if the stored copy is still current.
    public func fetchRevalidated(_ url: URL) async throws -> Stored {
        let name = Self.storeName(for: url)
        let bodyFile = storeDirectory.appending(path: name + ".body")
        let recordFile = storeDirectory.appending(path: name + ".meta.json")
        let storedBody = try? Data(contentsOf: bodyFile)
        let record = (try? Data(contentsOf: recordFile)).flatMap { try? JSON(parsing: $0) }
        let storedETag = record?["etag"]?.string
        let storedLastModified = record?["lastModified"]?.string
        let storedVersion = storedETag ?? storedLastModified ?? "stored"

        var request = URLRequest(url: url)
        if storedBody != nil {
            if let storedETag { request.setValue(storedETag, forHTTPHeaderField: "If-None-Match") }
            if let storedLastModified {
                request.setValue(storedLastModified, forHTTPHeaderField: "If-Modified-Since")
            }
        }

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await send(request)
        } catch let error as FetchError {
            throw error
        } catch {
            guard let storedBody else { throw error }
            return Stored(
                data: storedBody, lastModified: storedLastModified, version: storedVersion, offline: true)
        }

        if response.statusCode == 304, let storedBody {
            return Stored(
                data: storedBody, lastModified: storedLastModified, version: storedVersion, offline: false)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw FetchError.status(response.statusCode, url.absoluteString)
        }
        let etag = response.value(forHTTPHeaderField: "ETag")
        let lastModified = response.value(forHTTPHeaderField: "Last-Modified")
        if etag != nil || lastModified != nil {
            try? FileManager.default.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
            try? data.write(to: bodyFile, options: .atomic)
            let newRecord: JSON = [
                "url": .string(url.absoluteString),
                "etag": etag.map(JSON.string) ?? .null,
                "lastModified": lastModified.map(JSON.string) ?? .null,
            ]
            try? newRecord.serialized().write(to: recordFile, options: .atomic)
        }
        return Stored(
            data: data, lastModified: lastModified,
            version: etag ?? lastModified ?? "\(data.count):\(data.hashValue)", offline: false)
    }

    static func storeName(for url: URL) -> String {
        let raw = (url.host() ?? "") + url.path(percentEncoded: true)
        return String(raw.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? $0 : "_" })
    }
}
