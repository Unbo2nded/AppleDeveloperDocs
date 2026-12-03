import Foundation

/// Just enough HTML handling to read the developer.apple.com and swift.org pages that aren't built with DocC.
public enum HTMLText {
    static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "rsquo": "’", "lsquo": "‘",
        "rdquo": "”", "ldquo": "“", "mdash": "—", "ndash": "–", "hellip": "…", "trade": "™", "copy": "©",
        "reg": "®", "bull": "•", "middot": "·", "times": "×", "rarr": "→", "larr": "←", "shy": "",
    ]

    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return replace("&(#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z]+);", in: text, options: []) { match, source in
            let whole = source.substring(with: match.range)
            let name = source.substring(with: match.range(at: 1))
            if name.hasPrefix("#x") || name.hasPrefix("#X") {
                return UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) } ?? whole
            }
            if name.hasPrefix("#") {
                return UInt32(name.dropFirst(), radix: 10).flatMap(Unicode.Scalar.init).map { String($0) } ?? whole
            }
            return namedEntities[name] ?? whole
        }
    }

    /// The text of an HTML fragment on one line.
    public static func inlineText(_ html: String) -> String {
        let text = decodeEntities(replace("<[^>]+>", in: html) { _, _ in " " })
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard
            let regex = try? NSRegularExpression(
                pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[range])
    }

    static func replace(
        _ pattern: String, in text: String,
        options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators],
        with transform: (NSTextCheckingResult, NSString) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        let source = text as NSString
        var result = ""
        var location = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: location, length: match.range.location - location))
            result += transform(match, source)
            location = match.range.location + match.range.length
        }
        result += source.substring(from: location)
        return result
    }

    /// The main text of a page as Markdown: headings, paragraphs, lists, links and code blocks.
    public static func document(from html: String, baseURL: URL) -> (title: String, body: String) {
        let title = firstCapture("<title[^>]*>(.*?)</title>", in: html).map(inlineText) ?? baseURL.absoluteString
        var text =
            firstCapture("<main\\b[^>]*>(.*)</main>", in: html)
            ?? firstCapture("<body\\b[^>]*>(.*)</body>", in: html) ?? html

        text = replace("<!--.*?-->", in: text) { _, _ in "" }
        for tag in ["script", "style", "noscript", "svg", "nav", "header", "footer", "form", "template", "iframe",
            "button", "select"]
        {
            text = replace("<\(tag)\\b[^>]*>.*?</\(tag)>", in: text) { _, _ in " " }
        }

        // Code keeps its line breaks: set it aside until the rest is reflowed.
        var codeBlocks: [String] = []
        text = replace("<pre\\b[^>]*>(.*?)</pre>", in: text) { match, source in
            let code = decodeEntities(replace("<[^>]+>", in: source.substring(with: match.range(at: 1))) { _, _ in "" })
            codeBlocks.append(code.trimmingCharacters(in: .newlines))
            return "\n\n\u{1}\(codeBlocks.count - 1)\u{1}\n\n"
        }
        // Outside code, line breaks in the source are just spaces; the tags below make the real ones.
        text = replace("[\\r\\n\\t]+", in: text, options: []) { _, _ in " " }
        text = replace("\u{1}([0-9]+)\u{1}", in: text, options: []) { match, source in
            "\n\n\u{1}" + source.substring(with: match.range(at: 1)) + "\u{1}\n\n"
        }
        text = replace("<h([1-6])\\b[^>]*>(.*?)</h\\1>", in: text) { match, source in
            let level = Int(source.substring(with: match.range(at: 1))) ?? 2
            let heading = inlineText(source.substring(with: match.range(at: 2)))
            return heading.isEmpty ? "\n\n" : "\n\n" + String(repeating: "#", count: min(level + 1, 6)) + " " + heading + "\n\n"
        }
        text = replace("<a\\b[^>]*href=\"([^\"]*)\"[^>]*>(.*?)</a>", in: text) { match, source in
            let label = inlineText(source.substring(with: match.range(at: 2)))
            let href = decodeEntities(source.substring(with: match.range(at: 1)))
            guard !label.isEmpty else { return "" }
            guard !href.hasPrefix("#"), !href.lowercased().hasPrefix("javascript:"),
                let link = URL(string: href, relativeTo: baseURL)?.absoluteURL
            else { return label }
            return "[\(label)](\(link.absoluteString))"
        }
        text = replace("<(strong|b)\\b[^>]*>(.*?)</\\1>", in: text) { match, source in
            "**" + inlineText(source.substring(with: match.range(at: 2))) + "**"
        }
        text = replace("<(em|i)\\b[^>]*>(.*?)</\\1>", in: text) { match, source in
            "*" + inlineText(source.substring(with: match.range(at: 2))) + "*"
        }
        text = replace("<code\\b[^>]*>(.*?)</code>", in: text) { match, source in
            "`" + inlineText(source.substring(with: match.range(at: 1))) + "`"
        }
        text = replace("<li\\b[^>]*>", in: text) { _, _ in "\n- " }
        text = replace("<br\\s*/?>", in: text) { _, _ in "\n" }
        text = replace(
            "</?(p|div|section|article|aside|ul|ol|table|thead|tbody|tr|blockquote|dl|dd|dt|figure|figcaption|main)\\b[^>]*>",
            in: text
        ) { _, _ in "\n\n" }
        text = replace("<(td|th)\\b[^>]*>", in: text) { _, _ in " | " }
        text = replace("<[^>]+>", in: text) { _, _ in "" }
        text = decodeEntities(text)

        let lines = text.components(separatedBy: "\n").map { line in
            line.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        }
        var body = lines.joined(separator: "\n")
        // A list item whose text sat in its own paragraph: bring the text up to the bullet, drop empty bullets.
        body = replace("(?m)^-\\n+(?=[^-\\s])", in: body, options: []) { _, _ in "- " }
        body = replace("(?m)^-\\n", in: body, options: []) { _, _ in "" }
        body = replace("\n{3,}", in: body, options: []) { _, _ in "\n\n" }
        body = replace("\u{1}([0-9]+)\u{1}", in: body, options: []) { match, source in
            let index = Int(source.substring(with: match.range(at: 1))) ?? 0
            return index < codeBlocks.count ? "```\n\(codeBlocks[index])\n```" : ""
        }
        return (title, body.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
