#if os(macOS)
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The chrome drawn once it has settled in a window, where a scroll view scrolls and a marker's place is known: the
/// screen reads a template's own scroll view, and a held bar takes no room until its marker has scrolled away.
extension TemplateChromeTests {
    @Test("A template's own scroll view, scrolled down, folds its marked parts, and the room freed keeps them folded")
    func readsTheTemplatesScroll() {
        let log = ComponentLog()
        let grid = GridTemplate {
            ForEach(0..<80, id: \.self) { card in
                Text(verbatim: "Card \(card)")
                    .frame(height: 60)
            }
        } filters: {
            Text(verbatim: "Search")
            // Taller than the travel, as a line where things are delivered is.
            Text(verbatim: "Deliver to Pune")
                .frame(height: 44)
                .foldsOnScroll()
        }
        .defaultScrollAnchor(.bottom)
        .log(log.log)
        let window = WindowedView(grid, size: CGSize(width: 390, height: 844))
        defer { window.close() }
        let folded = LogCoverageTests.Written(.debug, "chrome state=folded")
        window.settle { log.written.contains(folded) }
        window.settle()
        #expect(log.written.filter { $0 == folded }.count == 1)
        #expect(!log.written.contains(LogCoverageTests.Written(.debug, "chrome state=shown")), "it never came back")
    }

    @Test("A screen whose only folding part comes and goes keeps its content, with what the app keeps in it")
    func markedPartComingAndGoingKeepsTheContent() {
        let line = LineShown()
        let appearances = Appearances()
        let window = WindowedView(
            ToggledLineGrid(line: line, appearances: appearances),
            size: CGSize(width: 390, height: 844)
        )
        defer { window.close() }
        line.isShown = false
        window.settle()
        line.isShown = true
        window.settle()
        #expect(appearances.count == 1, "the content was drawn anew \(appearances.count - 1) times")
    }

    @Test(
        "A marker in a lazy stack or a list's rows holds the bar as one in a plain stack does",
        arguments: [MarkerPlace.lazyStack, .list]
    )
    func markerHoldsFromAnyDepth(place: MarkerPlace) throws {
        let held = try #require(try Self.settledRedRows(of: Self.screen(marked: true, in: place)))
        let unheld = try #require(try Self.settledRedRows(of: Self.screen(marked: false, in: place)))
        #expect(held.upperBound > unheld.upperBound, "the held bar took the content's room")
    }

    @Test("A screen whose parts don't fold reads no scroll and writes no chrome")
    func unmarkedWritesNothing() {
        let log = ComponentLog()
        let grid = GridTemplate {
            ForEach(0..<80, id: \.self) { card in
                Text(verbatim: "Card \(card)")
                    .frame(height: 60)
            }
        } filters: {
            Text(verbatim: "Search")
        }
        .defaultScrollAnchor(.bottom)
        .log(log.log)
        let window = WindowedView(grid, size: CGSize(width: 390, height: 844))
        defer { window.close() }
        #expect(!log.written.contains { $0.message.hasPrefix("chrome") })
    }

    @Test("A bar held by a marker in view is drawn only once the marker has scrolled away: the content takes its room")
    func heldBarTakesNoRoom() throws {
        let held = try #require(try Self.settledRedRows(of: Self.screen(marked: true)))
        let unheld = try #require(try Self.settledRedRows(of: Self.screen(marked: false)))
        #expect(held.upperBound > unheld.upperBound, "the held bar took the content's room")
    }

    @Test("Where motion is reduced the held bar always shows, so nothing comes and goes")
    func reducedMotionShowsTheBar() throws {
        let held = try Self.settledRedRows(of: Self.screen(marked: true).theme(Theme(motion: .reduced)))
        let unheld = try Self.settledRedRows(of: Self.screen(marked: false).theme(Theme(motion: .reduced)))
        #expect(held == unheld)
    }

    @Test("A screen with a folding part draws it, and its pinned parts, while people are at the top")
    func foldingPartShowsAtTheTop() throws {
        func screen(folds: Bool) -> some View {
            TemplateScreen(GridTemplateEvents.self) { _ in
                ScrollView {
                    Color(ComponentDirection.red)
                        .frame(height: 2_000)
                }
            } top: { _ in
                Text(verbatim: "Search")
                Text(verbatim: "Deliver to Pune")
                    .modifier(FoldsIf(folds: folds))
            }
        }
        #expect(try Self.settledRedRows(of: screen(folds: true)) == Self.settledRedRows(of: screen(folds: false)))
    }

    /// Where a test puts the held bar's marker: in a lazy stack, as a template's sections are, or in a list's rows.
    enum MarkerPlace: Sendable {
        case lazyStack
        case list
    }

    /// A screen of red under a blue line, `marked` as the held bar's marker or not, over a blue bottom bar.
    private static func screen(marked: Bool) -> some View {
        TemplateScreen(GridTemplateEvents.self) { _ in
            ScrollView {
                VStack(spacing: 0) {
                    Color(ComponentDirection.blue)
                        .frame(height: 40)
                        .modifier(MarkedIf(isMarked: marked))
                    Color(ComponentDirection.red)
                        .frame(height: 2_000)
                }
            }
        } bottom: {
            Text(verbatim: "Add to Cart")
                .frame(maxWidth: .infinity, minHeight: 80)
                .background(Color(ComponentDirection.blue))
        }
    }

    /// The screen of ``screen(marked:)``, its line and red in `place`.
    private static func screen(marked: Bool, in place: MarkerPlace) -> some View {
        TemplateScreen(GridTemplateEvents.self) { _ in
            switch place {
            case .lazyStack:
                ScrollView {
                    LazyVStack(spacing: 0) {
                        Color(ComponentDirection.blue)
                            .frame(height: 40)
                            .modifier(MarkedIf(isMarked: marked))
                        Color(ComponentDirection.red)
                            .frame(height: 2_000)
                    }
                }
            case .list:
                List {
                    Color(ComponentDirection.blue)
                        .frame(height: 40)
                        .modifier(MarkedIf(isMarked: marked))
                    Color(ComponentDirection.red)
                        .frame(height: 2_000)
                }
                .listStyle(.plain)
            }
        } bottom: {
            Text(verbatim: "Add to Cart")
                .frame(maxWidth: .infinity, minHeight: 80)
                .background(Color(ComponentDirection.blue))
        }
    }

    /// The first and last rows, in pixels, where the content's red shows down the middle of `screen` on a phone's
    /// screen, once it has settled in a window; nil where it doesn't show.
    private static func settledRedRows(of screen: some View) throws -> ClosedRange<Int>? {
        let pixels = try ComponentDirection.drawSettled(
            screen.frame(width: 390, height: 844),
            in: .solid,
            direction: .leftToRight
        )
        let rows = (0..<pixels.height).filter { row in
            pixels.shows(ComponentDirection.red, column: pixels.width / 2, row: row)
        }
        guard let first = rows.first, let last = rows.last else { return nil }
        return first...last
    }
}

/// Whether the line a grid's filters fold is there: an app's state, which the test changes.
@MainActor @Observable
private final class LineShown {
    var isShown = true
}

/// How many times a view appeared: once while it keeps its identity.
@MainActor
private final class Appearances {
    var count = 0
}

/// A grid whose only folding part, a line where things are delivered, shows while `line` says, with a header that
/// counts its appearances.
private struct ToggledLineGrid: View {
    let line: LineShown
    let appearances: Appearances

    var body: some View {
        GridTemplate {
            ForEach(0..<80, id: \.self) { card in
                Text(verbatim: "Card \(card)")
                    .frame(height: 60)
            }
        } filters: {
            Text(verbatim: "Search")
            if line.isShown {
                Text(verbatim: "Deliver to Pune")
                    .foldsOnScroll()
            }
        } header: {
            Text(verbatim: "80 results")
                .onAppear { appearances.count += 1 }
        }
    }
}

/// Marks its content as the held bar's marker where `isMarked`.
private struct MarkedIf: ViewModifier {
    let isMarked: Bool

    func body(content: Content) -> some View {
        if isMarked {
            content.revealsBarOnceScrolledPast()
        } else {
            content
        }
    }
}

/// Marks its content to fold on scroll where `folds`.
private struct FoldsIf: ViewModifier {
    let folds: Bool

    func body(content: Content) -> some View {
        if folds {
            content.foldsOnScroll()
        } else {
            content
        }
    }
}
#endif
