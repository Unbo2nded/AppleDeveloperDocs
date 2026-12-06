import Foundation
import Testing

@testable import AppleDocsKit

/// Deployment targets, and what a page's availability means for them. None of these reach the network.
@Suite struct AvailabilityTests {
    func platforms(_ json: String) throws -> [JSON] {
        try JSON(parsing: Data(json.utf8)).items
    }

    @Test func readsATarget() {
        let cases: [(text: String, platform: String, version: [Int])] = [
            ("iOS 17.0", "iOS", [17, 0]),
            ("macOS 14", "macOS", [14]),
            ("watchos10.2", "watchOS", [10, 2]),
            (".macOS(.v14)", "macOS", [14]),
            (".macOS(.v10_15)", "macOS", [10, 15]),
            (".macOS(\"27.0\")", "macOS", [27, 0]),
            ("macOS v14", "macOS", [14]),
            ("Mac Catalyst 17.4", "Mac Catalyst", [17, 4]),
            ("macCatalyst 17.4", "Mac Catalyst", [17, 4]),
            ("xrOS 1.0", "visionOS", [1, 0]),
            ("iPadOS 18.0+", "iPadOS", [18, 0]),
        ]
        for (text, platform, version) in cases {
            #expect(
                Availability.target(text) == DeploymentTarget(platform: platform, version: version), "\(text)")
        }
    }

    @Test(arguments: ["17.0", "iOS", "Android 14", ""])
    func refusesWhatIsNotATarget(_ text: String) {
        #expect(Availability.target(text) == nil)
    }

    @Test func targetsComeAsAListAStringOrAnObject() throws {
        let expected = [
            DeploymentTarget(platform: "iOS", version: [17, 0]), DeploymentTarget(platform: "macOS", version: [14]),
        ]
        #expect(try Availability.targets(from: ["iOS 17.0", "macOS 14"]) == expected)
        #expect(try Availability.targets(from: "iOS 17.0, macOS 14") == expected)
        #expect(try Availability.targets(from: ["iOS": "17.0", "macOS": 14]) == expected)
        #expect(try Availability.targets(from: nil).isEmpty)
        // The first of two targets for one platform stands.
        #expect(try Availability.targets(from: ["iOS 17.0", "iOS 18.0"]).map(\.text) == ["iOS 17.0"])
        #expect(throws: ToolError.self) { try Availability.targets(from: ["Android 14"]) }
    }

    @Test func versionsCompareByNumberNotText() {
        #expect(Availability.isOlder([9, 0], than: [10, 0]))
        #expect(Availability.isOlder([17], than: [17, 1]))
        #expect(!Availability.isOlder([17], than: [17, 0]))
        #expect(!Availability.isOlder([26, 0], than: [17, 4]))
        #expect(Availability.text([14]) == "14.0")
    }

    @Test func anAPINewerThanTheTargetNeedsACheck() throws {
        let listed = try platforms(#"[{"name": "iOS", "introducedAt": "26.0"}, {"name": "macOS", "introducedAt": "26.0"}]"#)
        let assessment = Availability.assess(
            platforms: listed,
            targets: [DeploymentTarget(platform: "iOS", version: [17, 0]), DeploymentTarget(platform: "macOS", version: [26, 0])])
        #expect(assessment.flags == [.needsGuard])
        #expect(assessment.headline == "NEEDS AN AVAILABILITY CHECK")
        #expect(assessment.notes[0].contains("`if #available(iOS 26.0, *)`"))
        #expect(assessment.notes[1] == "macOS 26.0: available since 26.0.")
    }

    @Test func deprecationCarriesWhatReplacesIt() throws {
        let listed = try platforms(
            #"""
            [{"name": "iOS", "introducedAt": "13.0", "deprecatedAt": "27.3", "renamed": "foregroundStyle(_:)"},
             {"name": "macOS", "introducedAt": "10.15", "deprecatedAt": "27.3", "message": "use NavigationStack instead"}]
            """#)
        let targeted = Availability.assess(
            platforms: listed,
            targets: [DeploymentTarget(platform: "iOS", version: [17]), DeploymentTarget(platform: "macOS", version: [14])])
        #expect(targeted.headline == "DEPRECATED")
        #expect(targeted.notes == [
            "iOS 17.0: deprecated in 27.3 (renamed to `foregroundStyle(_:)`).",
            "macOS 14.0: deprecated in 27.3 (use NavigationStack instead).",
        ])
        // Without targets, deprecation on any platform is still reported.
        let untargeted = Availability.assess(platforms: listed, targets: [])
        #expect(untargeted.flags == [.deprecated])
        #expect(untargeted.notes == ["Deprecated in iOS 27.3, macOS 27.3 (renamed to `foregroundStyle(_:)`)"])
    }

    @Test func aPlatformThePageDoesNotListIsUnavailable() throws {
        let listed = try platforms(#"[{"name": "macOS", "introducedAt": "10.10"}]"#)
        let assessment = Availability.assess(
            platforms: listed,
            targets: [DeploymentTarget(platform: "iOS", version: [17]), DeploymentTarget(platform: "macOS", version: [14])])
        #expect(assessment.flags == [.unavailable])
        #expect(assessment.notes == ["iOS: not available. The page lists macOS.", "macOS 14.0: available since 10.10."])
    }

    @Test func iPadOSFallsBackToiOSAndCatalystHasItsOwnAttributeName() throws {
        let listed = try platforms(
            #"[{"name": "iOS", "introducedAt": "18.0"}, {"name": "Mac Catalyst", "introducedAt": "18.0", "beta": true}]"#)
        let assessment = Availability.assess(
            platforms: listed,
            targets: [
                DeploymentTarget(platform: "iPadOS", version: [17]), DeploymentTarget(platform: "Mac Catalyst", version: [17]),
            ])
        #expect(assessment.flags == [.needsGuard, .beta])
        #expect(assessment.headline == "NEEDS AN AVAILABILITY CHECK · BETA")
        #expect(assessment.notes[0].contains("`if #available(iOS 18.0, *)`"))
        #expect(assessment.notes[1].contains("`@available(macCatalyst 18.0, *)`"))
        #expect(assessment.notes[1].hasSuffix("; in beta."))
    }

    @Test func aPageWithoutPlatformsIsNotCalledOK() {
        let assessment = Availability.assess(platforms: [], targets: [DeploymentTarget(platform: "iOS", version: [17])])
        #expect(!assessment.known)
        #expect(assessment.headline == "NO AVAILABILITY INFORMATION")
    }
}

/// Turning a symbol's name into its documentation pages.
@Suite struct SymbolResolverTests {
    static let root = "https://developer.apple.com/documentation"
    let entries = [
        IndexEntry(title: "Image", url: "\(root)/swiftui/image", kind: "struct", parent: "Images"),
        IndexEntry(title: "var image: Image?", url: "\(root)/swiftui/asyncimagephase/image", kind: "property", parent: "AsyncImagePhase"),
        IndexEntry(title: "func onChange(of:initial:_:)", url: "\(root)/swiftui/view/onchange(of:initial:_:)", kind: "method", parent: "Model data"),
        IndexEntry(
            title: "func onChange<V>(of: V, perform: (V) -> Void) -> some View", url: "\(root)/swiftui/view/onchange(of:perform:)",
            kind: "method", parent: "Deprecated modifiers", deprecated: true),
        IndexEntry(title: "func onChange(of:initial:_:)", url: "\(root)/swiftui/scene/onchange(of:initial:_:)", kind: "method", parent: "Scene"),
        IndexEntry(title: "var button: NSStatusBarButton?", url: "\(root)/appkit/nsstatusitem/button", kind: "property", parent: "NSStatusItem"),
        IndexEntry(title: "var buttons: [NSButton]", url: "\(root)/appkit/nsalert/buttons", kind: "property", parent: "NSAlert"),
        IndexEntry(title: "NSStatusItem.Behavior", url: "\(root)/appkit/nsstatusitem/behavior-swift.struct", kind: "struct", parent: "NSStatusItem"),
        IndexEntry(title: "var behavior: NSStatusItem.Behavior", url: "\(root)/appkit/nsstatusitem/behavior-swift.property", kind: "property", parent: "NSStatusItem"),
        IndexEntry(title: "View layout", url: "\(root)/swiftui/view-layout", kind: "article", parent: "SwiftUI"),
        IndexEntry(title: "View", url: "\(root)/swiftui/view", kind: "protocol", parent: "View fundamentals"),
    ]

    func urls(_ name: String, limit: Int = 4) -> [String] {
        SymbolResolver.candidates(for: name, in: entries, limit: limit).entries
            .map { String($0.url.dropFirst(Self.root.count + 1)) }
    }

    @Test func tellsNamesFromAddresses() {
        #expect(SymbolResolver.isAddress("swiftui/navigationstack"))
        #expect(SymbolResolver.isAddress("/documentation/swiftui/view"))
        #expect(SymbolResolver.isAddress("https://developer.apple.com/documentation/swiftui/view"))
        #expect(!SymbolResolver.isAddress("NavigationStack"))
        #expect(!SymbolResolver.isAddress("View.onChange(of:initial:_:)"))
        #expect(!SymbolResolver.isAddress("Int./(_:_:)"))
    }

    @Test func splitsADottedNameOutsideItsArgumentList() {
        #expect(SymbolResolver.components(of: "NSStatusItem.button") == ["NSStatusItem", "button"])
        #expect(SymbolResolver.components(of: "View.onChange(of:initial:_:)") == ["View", "onChange(of:initial:_:)"])
        #expect(SymbolResolver.components(of: "Array<Element>.append(_:)") == ["Array", "append(_:)"])
        #expect(SymbolResolver.components(of: ".onChange(of:perform:)") == ["onChange(of:perform:)"])
        #expect(SymbolResolver.components(of: "Int.<(_:_:)") == ["Int", "<(_:_:)"])
        #expect(SymbolResolver.components(of: "  ").isEmpty)
    }

    @Test func dropsDocCsDisambiguationSuffixes() {
        #expect(SymbolResolver.pathComponents(of: "\(Self.root)/swiftui/graphicscontext/blendmode-swift.struct/color")
            == ["swiftui", "graphicscontext", "blendmode", "color"])
        #expect(SymbolResolver.pathComponents(of: "\(Self.root)/swiftui/filedocument/writablecontenttypes-289b3")
            == ["swiftui", "filedocument", "writablecontenttypes"])
        #expect(SymbolResolver.pathComponents(of: "\(Self.root)/swiftui/view/onchange(of:initial:_:)-8wgw9")
            == ["swiftui", "view", "onchange(of:initial:_:)"])
        // An operator's own "-" is not a suffix.
        #expect(SymbolResolver.pathComponents(of: "\(Self.root)/swift/int/-(_:_:)") == ["swift", "int", "-(_:_:)"])
        #expect(SymbolResolver.pathComponents(of: "\(Self.root)/swift/int/&-(_:_:)") == ["swift", "int", "&-(_:_:)"])
        #expect(SymbolResolver.pathComponents(of: "https://developer.apple.com/design/human-interface-guidelines").isEmpty)
    }

    @Test func readsASymbolsOwnNameFromItsTitle() {
        #expect(entries.map(SymbolResolver.name(of:)).prefix(9) == [
            "Image", "image", "onChange", "onChange", "onChange", "button", "buttons", "Behavior", "behavior",
        ])
    }

    @Test func caseTellsATypeFromAMember() {
        #expect(urls("Image") == ["swiftui/image"])
        #expect(urls("image") == ["swiftui/asyncimagephase/image"])
        #expect(urls("NSStatusItem.Behavior") == ["appkit/nsstatusitem/behavior-swift.struct"])
        #expect(urls("NSStatusItem.behavior") == ["appkit/nsstatusitem/behavior-swift.property"])
    }

    @Test func aMemberIsFoundByItsTypeNotItsTopicGroup() {
        #expect(urls("NSStatusItem.button") == ["appkit/nsstatusitem/button"])
        #expect(urls("View.onChange(of:initial:_:)") == ["swiftui/view/onchange(of:initial:_:)"])
        #expect(urls("SwiftUI.View.onChange(of:perform:)") == ["swiftui/view/onchange(of:perform:)"])
        #expect(urls("AppKit.NSStatusItem") .isEmpty)  // not in these entries
    }

    @Test func aNameWithoutLabelsListsItsOverloads() {
        #expect(urls("View.onChange") == ["swiftui/view/onchange(of:initial:_:)", "swiftui/view/onchange(of:perform:)"])
        let everywhere = SymbolResolver.candidates(for: "onChange", in: entries, limit: 2)
        #expect(everywhere.entries.count == 2)
        #expect(everywhere.total == 3)
        #expect(!everywhere.closest)
    }

    @Test func wrongLabelsGetTheSameNamedPages() {
        let match = SymbolResolver.candidates(for: "View.onChange(of:initial:)", in: entries, limit: 4)
        #expect(match.closest)
        #expect(match.entries.map(\.url).allSatisfy { $0.contains("/view/onchange(") })
        #expect(match.entries.count == 2)
    }

    @Test func articlesAreNotSymbols() {
        // "view-layout" must not answer for `View`, though its last five letters look like DocC's hash suffix.
        #expect(urls("View") == ["swiftui/view"])
        #expect(urls("Nonexistent").isEmpty)
    }
}

@Suite struct APICheckTests {
    static let page = #"""
        {"metadata": {"title": "glassEffect(_:in:)", "roleHeading": "Instance Method", "modules": [{"name": "SwiftUI"}],
                      "platforms": [{"name": "iOS", "introducedAt": "26.0"}, {"name": "macOS", "introducedAt": "26.0"}]},
         "abstract": [{"type": "text", "text": "Applies the Liquid Glass effect to a view."}],
         "primaryContentSections": [{"kind": "declarations", "declarations": [{"languages": ["swift"], "tokens": [
           {"kind": "keyword", "text": "func"}, {"kind": "text", "text": " "}, {"kind": "identifier", "text": "glassEffect"},
           {"kind": "text", "text": "() -> some View"}]}]},
           {"kind": "content", "content": [{"type": "paragraph", "inlineContent": [{"type": "text", "text": "A long discussion."}]}]}],
         "references": {}}
        """#

    @Test func aSummaryHasTheDeclarationAndTheVerdictButNotTheDiscussion() throws {
        let summary = APICheck.summary(
            of: try JSON(parsing: Data(Self.page.utf8)), webURL: "https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)",
            siteRoot: "https://developer.apple.com", targets: [DeploymentTarget(platform: "iOS", version: [17, 0])])
        #expect(summary.title == "glassEffect(_:in:)")
        #expect(summary.assessment.headline == "NEEDS AN AVAILABILITY CHECK")
        #expect(summary.body.hasPrefix(
            "Instance Method · SwiftUI\nhttps://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)\nAvailability: iOS 26.0+ · macOS 26.0+\n"))
        #expect(summary.body.contains("```swift\nfunc glassEffect() -> some View\n```"))
        #expect(summary.body.contains("Applies the Liquid Glass effect to a view."))
        #expect(summary.body.contains("- iOS 17.0: introduced in 26.0, after the deployment target 17.0."))
        #expect(!summary.body.contains("A long discussion."))
    }

    @Test func longDeclarationsAreCut() {
        #expect(APICheck.clipped(String(repeating: "x", count: 1_000), to: 900).count == 901)
        #expect(APICheck.clipped("short", to: 900) == "short")
    }

    @Test func theTallyCountsEachVerdict() {
        #expect(APICheck.tally(["OK", "DEPRECATED", "OK", "NOT FOUND"]) == "2 OK, 1 deprecated, 1 not found")
    }
}

/// `check_apple_api` refuses bad input before it fetches anything.
@Suite struct CheckToolTests {
    let tools = DocsTools()

    func call(_ arguments: [String: JSON]) async throws -> ToolOutput {
        try #require(await tools.call("check_apple_api", arguments))
    }

    @Test func symbolsAreRequired() async throws {
        let output = try await call([:])
        #expect(output.isError)
        #expect(output.text.contains("symbols is required"))
    }

    @Test func atMostTwentySymbols() async throws {
        let output = try await call(["symbols": .array((1...21).map { .string("Type\($0)") })])
        #expect(output.isError)
        #expect(output.text.contains("at most 20"))
    }

    @Test func aBadTargetIsNamed() async throws {
        let output = try await call(["symbols": ["NavigationStack"], "targets": ["Android 14"]])
        #expect(output.isError)
        #expect(output.text.contains("\"Android 14\" is not a deployment target"))
    }
}
