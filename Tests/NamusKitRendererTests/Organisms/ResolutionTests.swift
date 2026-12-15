import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRendererTesting
import Observation
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// What a node resolves to: formulas read only what they name, a guard without a value fails closed, and a node the
/// renderer can't draw shows its fallback. The remote gate's verdicts are the validator's: the renderer evaluates a
/// gated node's values and nothing more.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ResolutionTests {
    // MARK: Scopes

    static let scoped = MiniProject.home(
        manifest: #""state": { "count": { "type": "integer", "initial": 0 } }"#,
        extra: #""state": { "flag": { "type": "bool", "initial": false }, "other": { "type": "integer", "initial": 0 } },"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Text", "if": { "=": "screen.flag" }, "props": { "text": { "string": "home.title" } } },
          { "type": "Button", "props": { "title": { "string": "home.title" } },
            "modifiers": { "disabled": { "=": "app.count > 2" } } },
          { "type": "app.Chart", "fallback": { "type": "Text", "props": { "text": { "verbatim": "No chart" } } } },
          { "type": "app.Chart" }
        ] }
        """#
    )

    nonisolated static func chart(_ registry: inout Registry) {
        registry.add(ComponentSchema("app.Chart"))
    }

    @Test func aNodeWhoseIfIsFalseIsHiddenAndShowsWhenItTurnsTrue() async throws {
        let run = try await TestRun.start(Self.scoped, adding: Self.chart)
        let session = try await run.top()
        guard case .hidden = try run.resolution(["children", "0"], in: session) else {
            Issue.record("The node shows while its if is false")
            return
        }
        session.store.set(.bool(true), at: "flag")
        #expect(try run.resolve(["children", "0"], in: session)?.0.properties.text("text") == "Home")
    }

    @Test func aFormulaReadsOnlyTheStateItNames() async throws {
        let run = try await TestRun.start(Self.scoped, adding: Self.chart)
        let session = try await run.top()
        let context = run.context(session)
        let formula = try Formula(parsing: "screen.flag")
        let changed = Changed()
        withObservationTracking {
            _ = context.evaluate(formula, locals: LocalScope())
        } onChange: {
            changed.value = true
        }
        session.store.set(.integer(4), at: "other")
        run.runtime.appState.set(.integer(4), at: "count")
        #expect(!changed.value)
        session.store.set(.bool(true), at: "flag")
        #expect(changed.value)
    }

    @Test func aDisabledGuardFollowsItsState() async throws {
        let run = try await TestRun.start(Self.scoped, adding: Self.chart)
        let session = try await run.top()
        #expect(try run.resolve(["children", "1"], in: session)?.1.isDisabled == false)
        run.runtime.appState.set(.integer(3), at: "count")
        #expect(try run.resolve(["children", "1"], in: session)?.1.isDisabled == true)
    }

    // MARK: Fallbacks

    @Test func aComponentNothingDrawsShowsItsFallback() async throws {
        let run = try await TestRun.start(Self.scoped, adding: Self.chart)
        let session = try await run.top()
        guard case .fallback(.noAdapter, let fallback?) = try run.resolution(["children", "2"], in: session) else {
            Issue.record("The node without an adapter didn't fall back to its own fallback")
            return
        }
        #expect(fallback.type == "Text")
        guard case .fallback(.noAdapter, nil) = try run.resolution(["children", "3"], in: session) else {
            Issue.record("The node without an adapter or a fallback didn't fall back to the placeholder")
            return
        }
    }

    // MARK: The shop example

    /// A run of the shop example on its product screen, with `product` loaded and `settings` changed.
    func productScreen(_ product: Value = ShopContent.product(), showsRatings: Bool = true) async throws
        -> (TestRun, ScreenSession) {
        var contents = try ExampleProjects.contents("shop")
        if !showsRatings, let settings = contents["settings.namus.json"] {
            let text = String(decoding: settings, as: UTF8.self)
                .replacingOccurrences(of: #""default": true"#, with: #""default": false"#)
            contents["settings.namus.json"] = Data(text.utf8)
        }
        let run = try await TestRun.start(
            contents: contents,
            strings: try ExampleProjects.strings(contents),
            data: ["shop.product": [.loaded(product)], "shop.products": [.loaded(ShopContent.rows)]]
        )
        let instance = ScreenInstance(screen: "product", arguments: ["productID": .string("p-1")])
        #expect(run.runtime.navigation.push(instance))
        return (run, try await run.top())
    }

    /// The path of the product screen's `index`th row of content.
    static func content(_ index: Int) -> [String] {
        ["slots", "loaded", "children", "0", "children", String(index)]
    }

    /// The product as the screen holds it, past the door a loader's values pass, so a value missing a member reaches
    /// the formulas that read it.
    func hold(_ product: Value, in session: ScreenSession) {
        session.sources["product"]?.report(.loaded(product))
    }

    @Test func aRequiredPropertyWithoutAValueShowsTheFallbackNotAnEmptyNode() async throws {
        let (run, session) = try await productScreen()
        hold(ShopContent.product(title: .null), in: session)
        guard case .fallback(.propertyUnavailable("text"), nil) = try run.resolution(Self.content(2), in: session) else {
            Issue.record("A title without a value didn't fall back")
            return
        }
    }

    @Test func aGateWithoutAValueFailsClosed() async throws {
        var product = ShopContent.product()
        if case .record(var fields) = product {
            fields["stock"] = .record(["status": .string("inStock"), "remaining": .null])
            product = .record(fields)
        }
        let (run, session) = try await productScreen()
        hold(product, in: session)
        let bar = try #require(session.definition?.bottomBar)
        guard case .component(_, let modifiers) = run.context(session).resolve(
            bar,
            at: JSONPointer(tokens: ["bottomBar"]),
            locals: LocalScope()
        ) else {
            Issue.record("The add button isn't drawn")
            return
        }
        #expect(modifiers.isDisabled)
    }

    @Test func aGatedNodeShowsAsItsBundledSettingSays() async throws {
        let rating = Value.record(["average": .number(4.5), "count": .integer(12)])
        let (shown, shownSession) = try await productScreen(ShopContent.product(rating: rating))
        #expect(try shown.resolve(Self.content(5), in: shownSession) != nil)

        let (hidden, hiddenSession) = try await productScreen(ShopContent.product(rating: rating), showsRatings: false)
        guard case .hidden = try hidden.resolution(Self.content(5), in: hiddenSession) else {
            Issue.record("The ratings show while their setting is off")
            return
        }
    }

    @Test func aRemoteLimitOnlyBoundsItsControl() async throws {
        let (run, session) = try await productScreen()
        let stepper = try #require(try run.resolve(Self.content(7), in: session)).0
        #expect(stepper.properties.integer("maximum") == 10)
        #expect(stepper.properties.binding("value") != nil)
    }

    /// `DataPhaseView` is a view, so its slot choice is read on the main actor, as the suite runs.
    @Test func aDataPhaseFallsBackFromSlotToSlot() {
        #expect(DataPhaseView.slotNames(for: .loading) == ["loading"])
        #expect(DataPhaseView.slotNames(for: .loaded) == ["loaded"])
        #expect(DataPhaseView.slotNames(for: .empty) == ["empty", "loaded"])
        #expect(DataPhaseView.slotNames(for: .failed) == ["failed"])
    }
}

/// Whether an observed value changed.
final class Changed: @unchecked Sendable {
    var value = false
}
