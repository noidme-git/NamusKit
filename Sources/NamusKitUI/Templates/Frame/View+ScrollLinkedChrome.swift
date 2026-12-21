import SwiftUI

extension View {
    /// Folds this part of a template's pinned top bar away while people scroll down the template's content, and brings
    /// it back as they scroll up or reach the top: for a part people need now and then, such as where things are
    /// delivered or a row of tabs, beside one that stays, such as a search field.
    ///
    /// Mark the part inside the slot a template pins at its top, such as a ``GridTemplate``'s filters. The parts left
    /// unmarked stay pinned, and a screen with no marked part never folds, so each screen opts in. The part folds only
    /// once people have scrolled the theme's extra large spacing one way, so a small movement of the finger doesn't
    /// fold it or bring it back; it slides up under the parts above it in the theme's motion and takes no room while
    /// folded, so the content gains it. Keep the mark for the screen's life, as the screen reads the scroll only where
    /// a part folds; hide a part with an `if` and it simply isn't there to fold.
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
    /// Mark one view in the template's content. While any of it shows, or before people have scrolled down to it, the
    /// bar is held back and the content takes its room; once it has scrolled up out of the screen the bar comes in
    /// from the bottom edge in the theme's motion, and it goes again as people scroll back to the view. A screen with
    /// no marker shows its bar as always.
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

/// Whether a template's bottom bar is held back by a marker in its content that hasn't yet scrolled away: false where
/// there's no marker, so the bar shows. Several markers hold the bar while any of them does.
struct TemplateBarHold: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// The marker of ``SwiftUI/View/revealsBarOnceScrolledPast()``: it holds the bar until the view's foot has gone above
/// the top of its scroll view.
private struct TemplateBarMarker: ViewModifier {
    /// Whether the view has scrolled away above the top of its scroll view.
    @State private var hasScrolledPast = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { proxy in
                TemplateChromeLook.hasScrolledPast(foot: proxy.frame(in: .scrollView).maxY)
            } action: { isPast in
                hasScrolledPast = isPast
            }
            .preference(key: TemplateBarHold.self, value: !hasScrolledPast)
    }
}
