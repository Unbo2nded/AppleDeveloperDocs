import Foundation

/// A Swift Evolution proposal, with its status as swift.org publishes it.
public struct Proposal: Sendable {
    public let id: String
    public let title: String
    public let state: String
    public let version: String?
    public let reviewStart: String?
    public let reviewEnd: String?
    public let summary: String
    /// The proposal's file in the repository's proposals folder.
    public let link: String

    public var status: String {
        var text = state
        if let version, !version.isEmpty { text += ", Swift \(version)" }
        if let reviewStart, let reviewEnd { text += ", review \(reviewStart.prefix(10)) to \(reviewEnd.prefix(10))" }
        return text
    }

    /// The proposal's text in the Swift project's repository.
    public var markdownURL: URL? {
        guard link.range(of: "^[A-Za-z0-9._/-]+\\.md$", options: .regularExpression) != nil, !link.contains("..")
        else { return nil }
        return URL(string: "https://raw.githubusercontent.com/swiftlang/swift-evolution/main/proposals/" + link)
    }

    public var webURL: String { "https://github.com/swiftlang/swift-evolution/blob/main/proposals/" + link }
}

public enum Evolution {
    /// The feed swift.org's Swift Evolution dashboard is built from.
    public static let feedURL = URL(string: "https://download.swift.org/swift-evolution/v1/evolution.json")!

    public static func proposals(in feed: JSON) -> [Proposal] {
        (feed["proposals"]?.items ?? []).compactMap { item in
            guard let id = item["id"]?.string, let title = item["title"]?.string, let link = item["link"]?.string
            else { return nil }
            let status = item["status"]
            return Proposal(
                id: id, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                state: status?["state"]?.string ?? "unknown", version: status?["version"]?.string,
                reviewStart: status?["start"]?.string, reviewEnd: status?["end"]?.string,
                summary: item["summary"]?.string ?? "", link: link)
        }
    }

    /// "570", "se-570" and "SE-0570" all name SE-0570.
    public static func normalizedID(_ input: String) -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !text.isEmpty, text.allSatisfy(\.isNumber), let number = Int(text) {
            return "SE-" + String(format: "%04d", number)
        }
        let parts = text.split(separator: "-", maxSplits: 1)
        if parts.count == 2, let number = Int(parts[1]) { return "\(parts[0])-" + String(format: "%04d", number) }
        return text
    }

    /// Sorts newest first: by prefix, then by number.
    static func newestFirst(_ lhs: Proposal, _ rhs: Proposal) -> Bool {
        let left = lhs.id.split(separator: "-")
        let right = rhs.id.split(separator: "-")
        if left.first != right.first { return (left.first ?? "") < (right.first ?? "") }
        return (Int(left.last ?? "") ?? 0) > (Int(right.last ?? "") ?? 0)
    }
}
