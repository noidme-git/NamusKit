import SwiftUI

extension View {
    /// Folds this part of a template's pinned top bar away while people scroll down the template's content, and brings
    /// it back as they scroll up or reach the top: for a part people need now and then, such as where things are
    /// delivered or a row of tabs, beside one that stays, such as a search field.
    ///
    /// Mark the part inside the slot a template pins at its top, such as a ``GridTemplate``'s filters. The parts left
    /// unmarked stay pinned, and a screen with no marked part never folds, so each screen opts in. The part folds only
    /// once people have scrolled the theme's extra large spacing one way, so a small movement of the finger doesn't
    /// fold it or bring it back, and the content has gone past the part's own height, so its top never shows under the
    /// part folded; it slides up under the parts above it in the theme's motion and takes no room while folded, so the
    /// content gains it, and the room it frees or takes back never folds it or brings it back by itself. Show a marked
    /// part only now and then, such as where things are delivered once a place is known, with an `if`: the content
    /// keeps its place and what the app keeps in it, and a part that comes back shows.
    ///
    /// ```swift
    /// GridTemplate(phase: results.phase) {
    ///     ForEach(results.items) { item in ProductCard(item) }
    /// } filters: {
    ///     SearchField("Search for milk, bread and more") { openSearch() }
    ///     LocationLine("Deliver to Pune 411001") { choosePlace() }
    ///         .foldsOnScroll()
    /// }
    /// ```
    ///
    /// Nothing folds under Reduce Motion, where the theme's motion is reduced, or while VoiceOver runs, so a part
    /// never moves away from someone who can't see it go; a part folded as VoiceOver starts comes back. While folded,
    /// VoiceOver and Voice Control skip it and it takes no taps. Where the template draws its top bar in its content
    /// instead, as at accessibility text sizes, the part scrolls with the content and the mark changes nothing. The
    /// template writes the fold to the log at debug, as `chrome` with `folded` or `shown`, once each time it changes.
    ///
    /// - Made of: a mark the template's screen reads, which folds the part in the theme's motion as the scroll of the
    ///   template's content goes down and up.
    /// - Used by: an app's home, category and results screens.
    public func foldsOnScroll() -> some View {
        containerValue(\.foldsOnScroll, true)
    }

    /// Holds a template's bottom bar back until this view has scrolled away above the top of the screen: for a view
    /// that already offers what the bar does, such as a product's own buy box, so the bar shows only once that is out
    /// of sight.
    ///
    /// Mark one view in the template's content, at any depth: in its header, a section, a list's row or a card. While
    /// any of it shows, or before people have scrolled down to it, the bar is held back and the content takes its room;
    /// once it has scrolled up out of the screen the bar comes in from the bottom edge in the theme's motion, and it
    /// goes again as people scroll back to the view. A screen with no marker shows its bar as always. A list or a lazy
    /// stack makes a row only as people near it, so a marker in one far down the content holds the bar only from when
    /// its row is made: mark a view near the top, such as the header's, to hold the bar from the start.
    ///
    /// ```swift
    /// DetailTemplate(phase: item.phase) {
    ///     Section { ItemFacts(item) }
    /// } header: {
    ///     BuyBox(item)
    ///         .revealsBarOnceScrolledPast()
    /// } bar: {
    ///     ActionBar(primary: BarAction("Add to Cart") { cart.add(item) })
    /// }
    /// ```
    ///
    /// Under Reduce Motion, where the theme's motion is reduced, or while VoiceOver runs, the bar always shows, so
    /// nothing comes and goes and VoiceOver always reaches it. The template writes `barShown` to the log at debug each
    /// time the held bar comes in.
    ///
    /// - Made of: the view's place in its scroll view, which the template's screen reads to show its bar in the
    ///   theme's motion.
    /// - Used by: an app's product and booking screens.
    public func revealsBarOnceScrolledPast() -> some View {
        modifier(TemplateBarMarker())
    }
}

extension ContainerValues {
    /// Whether a part of a template's top bar folds away while people scroll down its content: see
    /// ``SwiftUI/View/foldsOnScroll()``.
    @Entry var foldsOnScroll = false
}

/// The markers in a screen's content that hold its bottom bar back: the screen keeps them and puts them in the
/// environment, where a marker reaches them from any depth, a list's rows and a lazy stack's as well as a plain
/// stack's, and shows its bar once none holds it. Several markers hold the bar while any of them does.
@MainActor @Observable
final class TemplateBarHolds {
    /// The markers holding the bar now.
    private var holding: Set<Namespace.ID> = []

    /// Whether any marker holds the bar back.
    var isHeld: Bool {
        !holding.isEmpty
    }

    /// Records whether the marker `marker` holds the bar: while it shows, or before people have scrolled to it.
    func set(_ marker: Namespace.ID, holds: Bool) {
        guard holding.contains(marker) != holds else { return }
        if holds {
            holding.insert(marker)
        } else {
            holding.remove(marker)
        }
    }
}

extension EnvironmentValues {
    /// The markers that hold the bottom bar of the screen around: none outside a template's screen.
    @Entry var templateBarHolds: TemplateBarHolds?
}

/// The marker of ``SwiftUI/View/revealsBarOnceScrolledPast()``: it holds the bar until the view's foot has gone above
/// the top of its scroll view, and lets it go as the view goes, as a list's row does once scrolled far away.
private struct TemplateBarMarker: ViewModifier {
    /// Whether the view has scrolled away above the top of its scroll view.
    @State private var hasScrolledPast = false
    /// This marker, among the screen's.
    @Namespace private var marker

    @Environment(\.templateBarHolds) private var holds

    func body(content: Content) -> some View {
        // Read here, in the body: a namespace read later, as the actions run, never matches itself.
        let marker = marker
        let holds = holds
        content
            .onGeometryChange(for: Bool.self) { proxy in
                TemplateChromeLook.hasScrolledPast(foot: proxy.frame(in: .scrollView).maxY)
            } action: { isPast in
                hasScrolledPast = isPast
                holds?.set(marker, holds: !isPast)
            }
            .onAppear {
                holds?.set(marker, holds: !hasScrolledPast)
            }
            .onDisappear {
                holds?.set(marker, holds: false)
            }
    }
}
