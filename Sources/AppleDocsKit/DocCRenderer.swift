import Foundation

/// Renders a DocC render node — the JSON behind every developer.apple.com and docs.swift.org page — as Markdown.
///
/// Content it doesn't know is shown as `[unsupported DocC …: kind]` rather than dropped.
public struct DocCRenderer {
    let node: JSON
    let references: [String: JSON]
    let siteRoot: String

    public init(node: JSON, siteRoot: String) {
        self.node = node
        self.references = node["references"]?.object ?? [:]
        self.siteRoot = siteRoot
    }

    public var title: String { node["metadata"]?["title"]?.string ?? "Untitled" }

    public func render() -> String {
        var parts = ["# " + title]
        if let line = summaryLine() { parts.append(line) }
        if let line = availabilityLine() { parts.append(line) }
        let abstract = inline(node["abstract"]?.items ?? [])
        if !abstract.isEmpty { parts.append(abstract) }
        if let deprecation = node["deprecationSummary"]?.array, !deprecation.isEmpty {
            parts.append(quote("**Deprecated:** " + blocks(deprecation)))
        }
        if let download = sampleCodeDownload() { parts.append(download) }
        for section in node["primaryContentSections"]?.items ?? [] {
            parts.append(primarySection(section))
        }
        for section in node["sections"]?.items ?? [] {
            parts.append(tutorialSection(section))
        }
        parts.append(groupedReferences(node["topicSections"]?.items ?? [], heading: "Topics", abstracts: true))
        parts.append(
            groupedReferences(node["relationshipsSections"]?.items ?? [], heading: "Relationships", abstracts: false))
        parts.append(groupedReferences(node["seeAlsoSections"]?.items ?? [], heading: "See Also", abstracts: true))
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    // MARK: Page header

    func summaryLine() -> String? {
        let metadata = node["metadata"]
        var items: [String] = []
        if let role = metadata?["roleHeading"]?.string { items.append(role) }
        let crumbs = (node["hierarchy"]?["paths"]?.items.first?.strings ?? [])
            .compactMap { references[$0]?["title"]?.string }
            .filter { $0 != "Technologies" }
        if !crumbs.isEmpty {
            items.append(crumbs.joined(separator: " › "))
        } else {
            let modules = (metadata?["modules"]?.items ?? []).compactMap { $0["name"]?.string }
            if !modules.isEmpty { items.append(modules.joined(separator: ", ")) }
        }
        return items.isEmpty ? nil : items.joined(separator: " · ")
    }

    func availabilityLine() -> String? {
        let platforms = (node["metadata"]?["platforms"]?.items ?? []).compactMap { platform -> String? in
            guard let name = platform["name"]?.string else { return nil }
            var text = name
            if let introduced = platform["introducedAt"]?.string { text += " \(introduced)+" }
            if let deprecated = platform["deprecatedAt"]?.string {
                text += " (deprecated in \(deprecated))"
            } else if platform["deprecated"]?.bool == true {
                text += " (deprecated)"
            }
            if platform["beta"]?.bool == true { text += " (beta)" }
            if platform["unavailable"]?.bool == true { text += " (unavailable)" }
            return text
        }
        return platforms.isEmpty ? nil : "Availability: " + platforms.joined(separator: " · ")
    }

    func sampleCodeDownload() -> String? {
        guard let identifier = node["sampleCodeDownload"]?["action"]?["identifier"]?.string,
            let reference = references[identifier], let link = href(reference)
        else { return nil }
        return "Download the sample code: \(link)"
    }

    // MARK: Sections

    func primarySection(_ section: JSON) -> String {
        let kind = section["kind"]?.string ?? "unknown"
        switch kind {
        case "declarations":
            let declarations = section["declarations"]?.items ?? []
            let rendered = declarations.map { declaration -> String in
                let code = (declaration["tokens"]?.items ?? []).compactMap { $0["text"]?.string }.joined()
                let languages = declaration["languages"]?.strings ?? []
                let syntax = languages.isEmpty || languages.contains("swift") ? "swift" : "objc"
                let platforms = declaration["platforms"]?.strings ?? []
                let note = declarations.count > 1 && !platforms.isEmpty ? "*\(platforms.joined(separator: ", "))*\n" : ""
                return note + "```\(syntax)\n\(code)\n```"
            }
            return rendered.isEmpty ? "" : "## Declaration\n\n" + rendered.joined(separator: "\n\n")
        case "parameters":
            let lines = (section["parameters"]?.items ?? []).map { parameter in
                listItem("- ", "`\(parameter["name"]?.string ?? "")`: " + blocks(parameter["content"]?.items ?? []))
            }
            return lines.isEmpty ? "" : "## Parameters\n\n" + lines.joined(separator: "\n")
        case "content":
            return blocks(section["content"]?.items ?? [])
        case "mentions":
            let lines = (section["mentions"]?.strings ?? []).map { referenceLine($0, abstract: false) }
            return lines.isEmpty ? "" : "## Mentioned in\n\n" + lines.joined(separator: "\n")
        case "attributes":
            let lines = (section["attributes"]?.items ?? []).map { attribute -> String in
                let name = attribute["title"]?.string ?? attribute["kind"]?.string ?? ""
                let value = attribute["value"]?.string ?? (attribute["values"]?.strings ?? []).joined(separator: ", ")
                return "- \(name): \(value)"
            }
            return lines.isEmpty ? "" : "## \(section["title"]?.string ?? "Attributes")\n\n" + lines.joined(separator: "\n")
        case "properties", "possibleValues", "restParameters", "restResponses", "restBody", "restHeaders",
            "restCookies":
            return itemsSection(section)
        case "restEndpoint":
            let code = (section["tokens"]?.items ?? []).compactMap { $0["text"]?.string }.joined()
            return "## \(section["title"]?.string ?? "Endpoint")\n\n```\n\(code)\n```"
        case "details":
            // A property list key: its raw name, the name Xcode shows, and its value type.
            let details = section["details"]
            var lines: [String] = []
            if let name = details?["name"]?.string { lines.append("- Key: `\(name)`") }
            if let title = details?["ideTitle"]?.string { lines.append("- Name in Xcode: \(title)") }
            let types = (details?["value"]?.items ?? []).compactMap { value -> String? in
                guard let type = value["baseType"]?.string else { return nil }
                return value["arrayMode"]?.bool == true ? "array of \(type)" : type
            }
            if !types.isEmpty { lines.append("- Type: \(types.joined(separator: " or "))") }
            return lines.isEmpty ? "" : "## \(section["title"]?.string ?? "Details")\n\n" + lines.joined(separator: "\n")
        default:
            return "[unsupported DocC section: \(kind)]"
        }
    }

    func itemsSection(_ section: JSON) -> String {
        let entries = section["items"]?.items ?? section["values"]?.items ?? section["parameters"]?.items ?? []
        var lines: [String] = []
        for entry in entries {
            var head = ""
            if let name = entry["name"]?.string {
                head = "`\(name)`"
            } else if let status = entry["status"]?.int {
                head = "\(status)"
            }
            if let reason = entry["reason"]?.string { head += " \(reason)" }
            let type = (entry["type"]?.items ?? []).compactMap { $0["text"]?.string }.joined()
            if !type.isEmpty { head += " (`\(type)`)" }
            if entry["required"]?.bool == true { head += ", required" }
            let body = blocks(entry["content"]?.items ?? [])
            lines.append(listItem("- ", body.isEmpty ? head : head + ": " + body))
        }
        if let content = section["content"]?.array { lines.append(blocks(content)) }
        let title = section["title"]?.string ?? section["kind"]?.string ?? ""
        return lines.isEmpty ? "" : "## \(title)\n\n" + lines.joined(separator: "\n")
    }

    func tutorialSection(_ section: JSON) -> String {
        let kind = section["kind"]?.string ?? "unknown"
        switch kind {
        case "hero", "contentAndMedia":
            return blocks(section["content"]?.items ?? [])
        case "tasks":
            return (section["tasks"]?.items ?? []).map(task).joined(separator: "\n\n")
        case "volume":
            return (section["chapters"]?.items ?? []).map { chapter -> String in
                var text = "## \(chapter["name"]?.string ?? "")"
                let content = blocks(chapter["content"]?.items ?? [])
                if !content.isEmpty { text += "\n\n" + content }
                let lines = (chapter["tutorials"]?.strings ?? []).map { referenceLine($0) }
                if !lines.isEmpty { text += "\n\n" + lines.joined(separator: "\n") }
                return text
            }.joined(separator: "\n\n")
        case "callToAction":
            let title = section["title"]?.string ?? ""
            let abstract = inline(section["abstract"]?.items ?? [])
            return [title.isEmpty ? "" : "## \(title)", abstract].filter { !$0.isEmpty }.joined(separator: "\n\n")
        case "assessments", "resources":
            return ""
        default:
            return "[unsupported DocC section: \(kind)]"
        }
    }

    func task(_ task: JSON) -> String {
        var parts = ["## " + (task["title"]?.string ?? "")]
        for content in task["contentSection"]?.items ?? [] {
            parts.append(blocks(content["content"]?.items ?? []))
        }
        var number = 0
        for step in task["stepsSection"]?.items ?? [] {
            guard step["type"]?.string == "step" else {
                parts.append(block(step))
                continue
            }
            number += 1
            var body = blocks(step["content"]?.items ?? [])
            let caption = blocks(step["caption"]?.items ?? [])
            if !caption.isEmpty { body += "\n\n" + caption }
            if let code = step["code"]?.string, let file = references[code], let lines = file["content"]?.array {
                let name = file["fileName"]?.string.map { "`\($0)`\n\n" } ?? ""
                body += "\n\n" + name + "```\(file["syntax"]?.string ?? "swift")\n"
                    + lines.compactMap(\.string).joined(separator: "\n") + "\n```"
            }
            parts.append(listItem("\(number). ", body))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    func groupedReferences(_ sections: [JSON], heading: String, abstracts: Bool) -> String {
        var groups: [String] = []
        for section in sections {
            let lines = (section["identifiers"]?.strings ?? []).map { referenceLine($0, abstract: abstracts) }
            guard !lines.isEmpty else { continue }
            var text = ""
            if let title = section["title"]?.string, !title.isEmpty { text += "### \(title)\n\n" }
            let abstract = inline(section["abstract"]?.items ?? [])
            if !abstract.isEmpty { text += abstract + "\n\n" }
            let discussion = blocks(section["discussion"]?["content"]?.items ?? [])
            if !discussion.isEmpty { text += discussion + "\n\n" }
            groups.append(text + lines.joined(separator: "\n"))
        }
        return groups.isEmpty ? "" : "## \(heading)\n\n" + groups.joined(separator: "\n\n")
    }

    // MARK: References

    func referenceLine(_ identifier: String, abstract: Bool = true) -> String {
        guard let reference = references[identifier] else { return "- \(identifier)" }
        var line = "- " + linkedTitle(reference, fallback: identifier)
        var flags: [String] = []
        if reference["deprecated"]?.bool == true { flags.append("deprecated") }
        if reference["beta"]?.bool == true { flags.append("beta") }
        if !flags.isEmpty { line += " (\(flags.joined(separator: ", ")))" }
        if abstract {
            let text = inline(reference["abstract"]?.items ?? [])
            if !text.isEmpty { line += " — " + text }
        }
        return line
    }

    func linkedTitle(_ reference: JSON, fallback: String, override: String? = nil) -> String {
        var title = override ?? reference["title"]?.string ?? fallback
        if override == nil, reference["kind"]?.string == "symbol" { title = "`\(title)`" }
        guard let link = href(reference) else { return title }
        return "[\(title)](\(link))"
    }

    func href(_ reference: JSON) -> String? {
        guard let url = reference["url"]?.string, !url.isEmpty else { return nil }
        if url.hasPrefix("https://") || url.hasPrefix("http://") { return url }
        if url.hasPrefix("/") { return siteRoot + url }
        return nil
    }

    // MARK: Block content

    func blocks(_ items: [JSON]) -> String {
        items.map(block).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    func block(_ element: JSON) -> String {
        let type = element["type"]?.string ?? "unknown"
        switch type {
        case "paragraph":
            return inline(element["inlineContent"]?.items ?? [])
        case "heading":
            let level = min(max(element["level"]?.int ?? 2, 2), 6)
            return String(repeating: "#", count: level) + " " + (element["text"]?.string ?? "")
        case "aside":
            let label = element["name"]?.string ?? (element["style"]?.string ?? "note").capitalized
            return quote("**\(label):** " + blocks(element["content"]?.items ?? []))
        case "codeListing":
            let code = (element["code"]?.strings ?? []).joined(separator: "\n")
            return "```\(element["syntax"]?.string ?? "")\n\(code)\n```"
        case "unorderedList":
            return (element["items"]?.items ?? []).map { listItem("- ", blocks($0["content"]?.items ?? [])) }
                .joined(separator: "\n")
        case "orderedList":
            let start = element["start"]?.int ?? 1
            return (element["items"]?.items ?? []).enumerated().map { offset, item in
                listItem("\(start + offset). ", blocks(item["content"]?.items ?? []))
            }.joined(separator: "\n")
        case "termList":
            return (element["items"]?.items ?? []).map { item in
                let term = inline(item["term"]?["inlineContent"]?.items ?? [])
                return listItem("- ", "**\(term)**: " + blocks(item["definition"]?["content"]?.items ?? []))
            }.joined(separator: "\n")
        case "table":
            return table(element)
        case "row":
            return (element["columns"]?.items ?? []).map { blocks($0["content"]?.items ?? []) }
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
        case "tabNavigator":
            return (element["tabs"]?.items ?? []).map { tab in
                "**\(tab["title"]?.string ?? "")**\n\n" + blocks(tab["content"]?.items ?? [])
            }.joined(separator: "\n\n")
        case "links":
            return (element["items"]?.strings ?? []).map { referenceLine($0) }.joined(separator: "\n")
        case "video":
            let alt = references[element["identifier"]?.string ?? ""]?["alt"]?.string ?? ""
            return alt.isEmpty ? "[Video]" : "[Video: \(alt)]"
        case "small":
            return inline(element["inlineContent"]?.items ?? [])
        case "thematicBreak":
            return "---"
        case "endpointExample", "dictionaryExample":
            var parts: [String] = []
            let summary = blocks(element["summary"]?.items ?? [])
            if !summary.isEmpty { parts.append(summary) }
            for key in ["example", "request", "response"] {
                if let example = element[key] { parts.append(block(example)) }
            }
            return parts.joined(separator: "\n\n")
        default:
            return "[unsupported DocC block: \(type)]"
        }
    }

    func table(_ element: JSON) -> String {
        let rows = (element["rows"]?.items ?? []).map { row in
            row.items.map { cell in
                blocks(cell.items).replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "|", with: "\\|")
            }
        }
        guard let first = rows.first, !first.isEmpty else { return "" }
        let width = rows.map(\.count).max() ?? first.count
        func line(_ cells: [String]) -> String {
            "| " + (cells + Array(repeating: "", count: width - cells.count)).joined(separator: " | ") + " |"
        }
        let hasHeader = element["header"]?.string == "row"
        let header = hasHeader ? first : Array(repeating: "", count: width)
        let body = hasHeader ? Array(rows.dropFirst()) : rows
        return ([line(header), "|" + String(repeating: " --- |", count: width)] + body.map(line))
            .joined(separator: "\n")
    }

    func listItem(_ marker: String, _ body: String) -> String {
        let pad = String(repeating: " ", count: marker.count)
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first else { return marker }
        return ([marker + first] + lines.dropFirst().map { $0.isEmpty ? "" : pad + $0 }).joined(separator: "\n")
    }

    func quote(_ body: String) -> String {
        body.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")
    }

    // MARK: Inline content

    func inline(_ items: [JSON]) -> String {
        items.map(inlineElement).joined()
    }

    func inlineElement(_ element: JSON) -> String {
        let children = element["inlineContent"]?.items ?? []
        let type = element["type"]?.string ?? "unknown"
        switch type {
        case "text":
            return element["text"]?.string ?? ""
        case "codeVoice":
            return "`" + (element["code"]?.string ?? "") + "`"
        case "emphasis", "newTerm":
            return "*" + inline(children) + "*"
        case "strong", "inlineHead":
            return "**" + inline(children) + "**"
        case "strikethrough":
            return "~~" + inline(children) + "~~"
        case "subscript", "superscript", "small":
            return inline(children)
        case "reference":
            let identifier = element["identifier"]?.string ?? ""
            let override =
                element["overridingTitle"]?.string
                ?? element["overridingTitleInlineContent"]?.array.map { inline($0) }
            guard let reference = references[identifier] else { return override ?? identifier }
            if reference["type"]?.string == "image" { return image(reference) }
            if element["isActive"]?.bool == false { return override ?? reference["title"]?.string ?? identifier }
            return linkedTitle(reference, fallback: identifier, override: override)
        case "link":
            let destination = element["destination"]?.string ?? ""
            let title = element["title"]?.string ?? destination
            return destination.isEmpty ? title : "[\(title)](\(destination))"
        case "image":
            return image(references[element["identifier"]?.string ?? ""])
        default:
            return "[unsupported DocC inline: \(type)]"
        }
    }

    func image(_ reference: JSON?) -> String {
        let alt = reference?["alt"]?.string ?? ""
        return alt.isEmpty ? "[Image]" : "[Image: \(alt)]"
    }
}
