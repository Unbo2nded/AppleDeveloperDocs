import Foundation
import Testing

@testable import AppleDocsKit

@Suite struct ResolverTests {
    func page(_ input: String) throws -> DocCPage {
        guard case .docc(let page) = try DocResolver.resolve(input) else {
            throw ToolError("\(input) did not resolve to a DocC page")
        }
        return page
    }

    @Test func barePathIsAppleDocumentation() throws {
        let page = try page("appkit/NSStatusItem")
        #expect(page.dataURL.absoluteString == "https://developer.apple.com/tutorials/data/documentation/appkit/nsstatusitem.json")
        #expect(page.webURL.absoluteString == "https://developer.apple.com/documentation/appkit/nsstatusitem")
        #expect(page.siteRoot == "https://developer.apple.com")
    }

    @Test func symbolPathKeepsItsArgumentList() throws {
        let page = try page("https://developer.apple.com/documentation/swiftui/view/frame(width:height:alignment:)")
        #expect(
            page.dataURL.absoluteString
                == "https://developer.apple.com/tutorials/data/documentation/swiftui/view/frame(width:height:alignment:).json")
    }

    @Test func humanInterfaceGuidelines() throws {
        let page = try page("https://developer.apple.com/design/human-interface-guidelines/the-menu-bar/")
        #expect(
            page.dataURL.absoluteString
                == "https://developer.apple.com/tutorials/data/design/human-interface-guidelines/the-menu-bar.json")
    }

    @Test func swiftBook() throws {
        let page = try page(
            "https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency#Defining")
        #expect(
            page.dataURL.absoluteString
                == "https://docs.swift.org/swift-book/data/documentation/the-swift-programming-language/concurrency.json")
        #expect(page.siteRoot == "https://docs.swift.org/swift-book")
        #expect(try self.page("swift-book").webURL.absoluteString.hasSuffix("/the-swift-programming-language"))
    }

    @Test func swiftOrgDocCSite() throws {
        let page = try page("https://www.swift.org/migration/documentation/migrationguide/dataracesafety")
        #expect(
            page.dataURL.absoluteString
                == "https://www.swift.org/migration/data/documentation/migrationguide/dataracesafety.json")
    }

    @Test func otherPagesAreHTMLOrVideos() throws {
        #expect(
            try DocResolver.resolve("https://developer.apple.com/app-store/review/guidelines/")
                == .html(URL(string: "https://developer.apple.com/app-store/review/guidelines/")!))
        #expect(
            try DocResolver.resolve("https://developer.apple.com/videos/play/wwdc2025/219/")
                == .video(URL(string: "https://developer.apple.com/videos/play/wwdc2025/219/")!))
    }

    @Test func otherHostsAreRefused() {
        #expect(throws: FetchError.self) { try DocResolver.resolve("https://example.com/documentation/x") }
        #expect(throws: FetchError.self) { try DocResolver.resolve("https://developer.apple.com.example.com/documentation/x") }
    }
}

@Suite struct AllowedHostTests {
    @Test(arguments: [
        "https://developer.apple.com/documentation/appkit",
        "https://docs.swift.org/swift-book/index/index.json",
        "https://download.swift.org/swift-evolution/v1/evolution.json",
        "https://raw.githubusercontent.com/swiftlang/swift-evolution/main/proposals/0430-transferring-parameters-and-results.md",
    ])
    func allowed(_ address: String) {
        #expect(AllowedHosts.allows(URL(string: address)!))
    }

    @Test(arguments: [
        "http://developer.apple.com/documentation/appkit",
        "https://developer.apple.com.example.com/documentation",
        "https://idmsa.apple.com/IDMSWebAuth/signin",
        "https://www.apple.com/",
        "https://raw.githubusercontent.com/someone/else/main/x.md",
        "https://raw.githubusercontent.com/swiftlang/swift-evolution/../../someone/else/x.md",
        "https://user@developer.apple.com/documentation",
        "https://developer.apple.com:8443/documentation",
    ])
    func refused(_ address: String) {
        #expect(!AllowedHosts.allows(URL(string: address)!))
    }
}

@Suite struct RendererTests {
    @Test func rendersBlocksAndMarksUnknownOnes() throws {
        let json = """
            {"metadata": {"title": "Widget", "roleHeading": "Class", "platforms": [{"name": "macOS", "introducedAt": "14.0"}]},
             "abstract": [{"type": "text", "text": "A thing that "}, {"type": "codeVoice", "code": "runs"}, {"type": "text", "text": "."}],
             "primaryContentSections": [
               {"kind": "declarations", "declarations": [{"languages": ["swift"], "tokens": [{"kind": "keyword", "text": "class"}, {"kind": "text", "text": " "}, {"kind": "identifier", "text": "Widget"}]}]},
               {"kind": "content", "content": [
                 {"type": "heading", "level": 2, "text": "Overview", "anchor": "overview"},
                 {"type": "paragraph", "inlineContent": [{"type": "text", "text": "See "}, {"type": "reference", "identifier": "doc://kit/documentation/kit/gadget", "isActive": true}, {"type": "text", "text": "."}]},
                 {"type": "aside", "style": "note", "name": "Note", "content": [{"type": "paragraph", "inlineContent": [{"type": "text", "text": "Careful."}]}]},
                 {"type": "codeListing", "syntax": "swift", "code": ["let widget = Widget()", "widget.run()"]},
                 {"type": "unorderedList", "items": [{"content": [{"type": "paragraph", "inlineContent": [{"type": "text", "text": "One"}]}]}]},
                 {"type": "table", "header": "row", "rows": [[[{"type": "paragraph", "inlineContent": [{"type": "text", "text": "Key"}]}], [{"type": "paragraph", "inlineContent": [{"type": "text", "text": "Value"}]}]], [[{"type": "paragraph", "inlineContent": [{"type": "text", "text": "a"}]}], [{"type": "paragraph", "inlineContent": [{"type": "text", "text": "b"}]}]]]},
                 {"type": "mystery"}
               ]}
             ],
             "topicSections": [{"title": "Gadgets", "identifiers": ["doc://kit/documentation/kit/gadget"]}],
             "references": {"doc://kit/documentation/kit/gadget": {"type": "topic", "kind": "symbol", "title": "Gadget", "url": "/documentation/kit/gadget", "abstract": [{"type": "text", "text": "A gadget."}]}}
            }
            """
        let markdown = DocCRenderer(node: try JSON(parsing: Data(json.utf8)), siteRoot: "https://developer.apple.com").render()
        #expect(markdown.hasPrefix("# Widget\n\nClass\n\nAvailability: macOS 14.0+\n\nA thing that `runs`."))
        #expect(markdown.contains("## Declaration\n\n```swift\nclass Widget\n```"))
        #expect(markdown.contains("See [`Gadget`](https://developer.apple.com/documentation/kit/gadget)."))
        #expect(markdown.contains("> **Note:** Careful."))
        #expect(markdown.contains("```swift\nlet widget = Widget()\nwidget.run()\n```"))
        #expect(markdown.contains("- One"))
        #expect(markdown.contains("| Key | Value |\n| --- | --- |\n| a | b |"))
        #expect(markdown.contains("[unsupported DocC block: mystery]"))
        #expect(markdown.contains("## Topics\n\n### Gadgets\n\n- [`Gadget`](https://developer.apple.com/documentation/kit/gadget) — A gadget."))
    }
}

@Suite struct SearchTests {
    let entries = [
        IndexEntry(title: "NSStatusBar", url: "https://developer.apple.com/documentation/appkit/nsstatusbar", kind: "class", parent: "AppKit"),
        IndexEntry(title: "NSStatusItem", url: "https://developer.apple.com/documentation/appkit/nsstatusitem", kind: "class", parent: "AppKit"),
        IndexEntry(title: "button", url: "https://developer.apple.com/documentation/appkit/nsstatusitem/button", kind: "property", parent: "NSStatusItem"),
        IndexEntry(title: "button", url: "https://developer.apple.com/documentation/appkit/nsalert/buttons", kind: "property", parent: "NSAlert"),
    ]

    @Test func exactTitleComesFirst() {
        #expect(Searcher.rank("NSStatusItem", in: entries, limit: 5).entries.first?.title == "NSStatusItem")
    }

    @Test func typographicQuotesMatchPlainOnes() {
        #expect(Searcher.normalized("What’s “new” — Now") == "what's \"new\" - now")
        let articles = [
            IndexEntry(title: "What’s new in SwiftUI", url: "https://developer.apple.com/a", kind: "article", parent: "SwiftUI")
        ]
        let found = Searcher.rank("What's new in SwiftUI", in: articles, limit: 5)
        #expect(found.entries.map(\.url) == ["https://developer.apple.com/a"])
        #expect(!found.partial)
    }

    @Test func closestTitlesWhenNoneHasEveryWord() {
        let guidelines = [
            IndexEntry(title: "Toolbars", url: "https://developer.apple.com/t", kind: "guideline", parent: "Menus and actions"),
            IndexEntry(title: "The menu bar", url: "https://developer.apple.com/m", kind: "guideline", parent: "Menus and actions"),
            IndexEntry(title: "Sliders", url: "https://developer.apple.com/s", kind: "guideline", parent: "Selection and input"),
        ]
        let found = Searcher.rank("menu bar extras", in: guidelines, limit: 5)
        #expect(found.partial)
        #expect(found.entries.first?.url == "https://developer.apple.com/m")
        #expect(!found.entries.contains { $0.url == "https://developer.apple.com/s" })
        #expect(Searcher.rank("nothing like this", in: guidelines, limit: 5).entries.isEmpty)
    }

    @Test func commonWordsDontCountAsMatches() {
        #expect(Searcher.words(of: "what's new in swiftui") == ["what", "new", "swiftui"])
        #expect(Searcher.words(of: "in the") == ["in", "the"])
        let samples = [
            IndexEntry(title: "Planning travel in a SwiftUI app", url: "https://developer.apple.com/p", kind: "sampleCode", parent: "View fundamentals")
        ]
        #expect(Searcher.rank("Wizards in SwiftUI", in: samples, limit: 5).entries.isEmpty)
    }

    @Test func declarationTitlesMatchByName() {
        #expect(IndexEntry.name(of: "var button: nsstatusbarbutton?") == "button")
        #expect(IndexEntry.name(of: "static var removalallowed: nsstatusitem.behavior") == "removalallowed")
        #expect(IndexEntry.name(of: "func removestatusitem(nsstatusitem)") == "removestatusitem")
        #expect(IndexEntry.name(of: "init(frame:)") == "init")
        let entries = [
            IndexEntry(title: "func buttonAction()", url: "https://developer.apple.com/a", kind: "method", parent: "X"),
            IndexEntry(title: "var button: NSStatusBarButton?", url: "https://developer.apple.com/b", kind: "property", parent: "NSStatusItem"),
        ]
        #expect(Searcher.rank("button", in: entries, limit: 2).entries.first?.url == "https://developer.apple.com/b")
    }

    @Test func parentTitleNarrowsMembers() {
        let hits = Searcher.rank("NSStatusItem button", in: entries, limit: 5).entries
        #expect(hits.map(\.url) == ["https://developer.apple.com/documentation/appkit/nsstatusitem/button"])
    }

    @Test func flattensANavigatorIndex() throws {
        let index = """
            {"interfaceLanguages": {"swift": [{"title": "AppKit", "path": "/documentation/appkit", "type": "module", "children": [
              {"title": "Menus", "type": "groupMarker"},
              {"title": "NSStatusItem", "path": "/documentation/appkit/nsstatusitem", "type": "class", "children": [
                {"title": "button", "path": "/documentation/appkit/nsstatusitem/button", "type": "property"}]}]}]}}
            """
        let flattened = IndexEntry.entries(fromIndex: try JSON(parsing: Data(index.utf8)), siteRoot: "https://developer.apple.com")
        #expect(flattened.map(\.title) == ["AppKit", "NSStatusItem", "button"])
        #expect(flattened.last?.parent == "NSStatusItem")
    }
}

@Suite struct TextTests {
    @Test func decodesEntities() {
        #expect(HTMLText.decodeEntities("a &amp; b &#39;c&#x2019; &mdash; &unknown;") == "a & b 'c’ — &unknown;")
    }

    @Test func readsATranscript() {
        let html = """
            <h1>Meet Something</h1><meta name="description" content="A talk &amp; more">
            <section id="transcript-content"><p><span class="sentence"><span data-start="7.0">Hello </span></span><span class="sentence"><span data-start="9.0">world.</span></span></p><p><span data-start="65.5">Later.</span></p></section>
            """
        let video = WWDC.video(in: html, url: URL(string: "https://developer.apple.com/videos/play/wwdc2025/1/")!)
        #expect(video.title == "Meet Something")
        #expect(video.details == "A talk & more")
        #expect(video.transcript == ["[0:07] Hello world.", "[1:05] Later."])
    }

    @Test func videoAddresses() throws {
        #expect(try WWDC.videoURL("wwdc2025/219").absoluteString == "https://developer.apple.com/videos/play/wwdc2025/219/")
        #expect(try WWDC.videoURL("tech-talks-111").absoluteString == "https://developer.apple.com/videos/play/tech-talks/111/")
        #expect(
            try WWDC.videoURL("https://developer.apple.com/videos/play/wwdc2024/10136/").absoluteString
                == "https://developer.apple.com/videos/play/wwdc2024/10136/")
    }

    @Test func proposalIDs() {
        #expect(Evolution.normalizedID("430") == "SE-0430")
        #expect(Evolution.normalizedID("se-430") == "SE-0430")
        #expect(Evolution.normalizedID("ST-0001") == "ST-0001")
    }

    @Test func pagesStayWithinTheirSize() {
        let paragraph = String(repeating: "word ", count: 2_000)  // 10,000 bytes
        let text = Array(repeating: paragraph, count: 12).joined(separator: "\n\n")
        let pages = Pager.pages(text, size: 40_000)
        #expect(pages.count == 4)
        #expect(pages.allSatisfy { $0.utf8.count <= 40_000 })
        #expect(pages.joined(separator: "\n\n") == text)
    }
}
