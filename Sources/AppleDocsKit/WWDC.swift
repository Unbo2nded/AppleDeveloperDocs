import Foundation

/// developer.apple.com/videos: WWDC sessions and other Apple developer videos, with their transcripts.
public enum WWDC {
    public struct Video: Sendable {
        public let title: String
        /// Description, chapters, resources and related videos.
        public let details: String
        /// The code shown in the session, with the time each piece appears.
        public let code: String
        public let chapterSummaries: String
        public let transcript: [String]
    }

    public struct Listing: Sendable {
        public let id: String
        public let title: String
        public let category: String
        public let duration: String
        public let url: String
    }

    /// The event of the most recent WWDC: this year's from June on, last year's before.
    public static func latestEvent(now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month], from: now)
        let year = parts.year ?? 2026
        return "wwdc\((parts.month ?? 1) >= 6 ? year : year - 1)"
    }

    /// Accepts a developer.apple.com/videos/play/… URL or `event/number`, like `wwdc2025/219`.
    public static func videoURL(_ input: String) throws -> URL {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let regex = try? NSRegularExpression(
                pattern: "(?:videos/play/)?([a-z0-9-]+?)[/-]([0-9]+)/?$", options: [.caseInsensitive]),
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let event = Range(match.range(at: 1), in: text), let number = Range(match.range(at: 2), in: text)
        else {
            throw ToolError(
                "Give a video as a developer.apple.com/videos/play/… URL or as event/number, like wwdc2025/219.")
        }
        return try DocResolver.checked(
            "https://developer.apple.com/videos/play/\(text[event].lowercased())/\(text[number])/")
    }

    public static func video(in html: String, url: URL) -> Video {
        let title = HTMLText.firstCapture("<h1[^>]*>(.*?)</h1>", in: html).map(HTMLText.inlineText) ?? ""
        let parts = supplements(in: html)
        func markdown(_ id: String) -> String {
            guard let part = parts[id] else { return "" }
            // The tab's own <li>, and the title the page already gives, aren't content.
            var content = HTMLText.replace("^<li class=\"supplement [^>]*>", in: part) { _, _ in "" }
            content = HTMLText.replace("<h1\\b[^>]*>.*?</h1>", in: content) { _, _ in "" }
            return HTMLText.document(from: "<body>" + content + "</body>", baseURL: url).body
        }
        var details = markdown("details")
        if details.isEmpty {
            details =
                HTMLText.firstCapture("<meta name=\"description\" content=\"([^\"]*)\"", in: html)
                .map(HTMLText.decodeEntities) ?? ""
        }
        var transcript: [String] = []
        if let section = HTMLText.firstCapture("<section id=\"transcript-content\">(.*?)</section>", in: html) {
            for paragraph in section.components(separatedBy: "<p>") {
                let text = HTMLText.inlineText(paragraph)
                guard !text.isEmpty else { continue }
                let start = HTMLText.firstCapture("data-start=\"([0-9.]+)\"", in: paragraph).flatMap(Double.init)
                transcript.append((start.map { "[\(timestamp($0))] " } ?? "") + text)
            }
        }
        return Video(
            title: title, details: details, code: markdown("sample-code"), chapterSummaries: markdown("summary"),
            transcript: transcript)
    }

    /// A video page's tabs — details, transcript, sample-code, summary — by id.
    static func supplements(in html: String) -> [String: String] {
        let marker = "<li class=\"supplement "
        var result: [String: String] = [:]
        for piece in html.components(separatedBy: marker).dropFirst() {
            guard let id = HTMLText.firstCapture("data-supplement-id=\"([^\"]+)\"", in: String(piece.prefix(400)))
            else { continue }
            // The last tab runs on into the rest of the page; each tab's content ends with </section></li>.
            var part = marker + piece
            if let end = part.range(of: "</section>\\s*</li>", options: .regularExpression) {
                part = String(part[..<end.upperBound])
            }
            result[id] = part
        }
        return result
    }

    public static func listings(in html: String, event: String) -> [Listing] {
        var results: [Listing] = []
        var seen = Set<String>()
        for card in html.components(separatedBy: "<a href=\"/videos/play/\(event)/").dropFirst() {
            guard let end = card.firstIndex(of: "/") else { continue }
            let id = String(card[..<end])
            guard !id.isEmpty, id.allSatisfy(\.isNumber), seen.insert(id).inserted else { continue }
            let title =
                HTMLText.firstCapture("class=\"vc-card__title\"[^>]*>(.*?)</", in: card).map(HTMLText.inlineText) ?? ""
            guard !title.isEmpty else { continue }
            let category =
                HTMLText.firstCapture("data-category=\"([^\"]*)\"", in: card)
                .map { HTMLText.decodeEntities($0).replacingOccurrences(of: "-", with: " ") } ?? ""
            let duration = HTMLText.firstCapture("vc-card__duration\"[^>]*>([^<]*)<", in: card) ?? ""
            results.append(
                Listing(
                    id: id, title: title, category: category, duration: duration,
                    url: "https://developer.apple.com/videos/play/\(event)/\(id)/"))
        }
        return results
    }

    static func timestamp(_ seconds: Double) -> String {
        let total = Int(seconds)
        let (hours, minutes, secs) = (total / 3600, (total % 3600) / 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}
