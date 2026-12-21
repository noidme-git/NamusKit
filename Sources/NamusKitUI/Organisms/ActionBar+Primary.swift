import SwiftUI

extension ActionBar {
    /// Creates an action bar whose primary is the app's own view, such as a system payment button, with a summary.
    ///
    /// The bar gives the app's view the room and the height of its own buttons, and never restyles it: the view keeps
    /// its own look, words, accessibility and logs. Use it for a button the system draws, which an app mustn't restyle;
    /// for the app's own action, give a ``BarAction``, which the bar draws in its style.
    ///
    /// ```swift
    /// ActionBar(secondary: BarAction("Add to cart") { add() }) {
    ///     PaySystemButton { pay() }
    /// } summary: {
    ///     PriceLabel(cart.total)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - leading: Actions before the summary, such as Store and Chat, shown as icon buttons where there's room, or in
    ///     a menu; none by default.
    ///   - secondary: Another action, before the primary; none by default.
    ///   - primary: The app's view, such as a system button: as tall as the bar's buttons, in the room left beside the
    ///     summary.
    ///   - summary: What the actions are about, such as a price, at the bar's leading edge.
    public init(
        leading: [BarAction] = [],
        secondary: BarAction? = nil,
        @ViewBuilder primary: () -> Primary,
        @ViewBuilder summary: () -> Summary
    ) {
        self.init(
            isLoading: false,
            leading: leading,
            primary: .hosted(primary()),
            secondary: secondary,
            summaryAccessibility: ActionBarLook.summaryAccessibility,
            summary: summary()
        )
    }
}

extension ActionBar where Summary == EmptyView {
    /// Creates an action bar without a summary whose primary is the app's own view, such as a system payment button,
    /// which shares the bar's width with the secondary.
    ///
    /// - Parameters:
    ///   - leading: Actions before the others, shown as icon buttons where there's room, or in a menu; none by default.
    ///   - secondary: Another action, before the primary; none by default.
    ///   - primary: The app's view, such as a system button: as tall as the bar's buttons, never restyled.
    public init(leading: [BarAction] = [], secondary: BarAction? = nil, @ViewBuilder primary: () -> Primary) {
        self.init(leading: leading, secondary: secondary, primary: primary) { EmptyView() }
    }
}

/// What a bar's primary is: an action it draws as its primary button, or the app's own view, such as a system button,
/// which it gives room and height and never restyles.
enum ActionBarPrimary<Hosted: View> {
    /// The app's action, in the bar's primary button.
    case action(BarAction)
    /// The app's own view.
    case hosted(Hosted)

    /// The app's action, where the bar draws its button; nil for the app's own view.
    var action: BarAction? {
        if case .action(let action) = self { action } else { nil }
    }
}

/// The app's own primary, such as a system button, in the room the bar gives it and at the height of the bar's own
/// buttons: a line of a button's label, with a button's padding, holds the place, hidden, and the app's view fills it
/// as it is, never restyled.
struct ActionBarHostedPrimary<Hosted: View>: View {
    private let hosted: Hosted

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.controlSize) private var controlSize

    /// The app's `hosted` view.
    init(_ hosted: Hosted) {
        self.hosted = hosted
    }

    var body: some View {
        let metrics = ButtonMetrics(controlSize, sizes: theme.sizes)
        Text(verbatim: " ")
            .textLook(.controlLabel(metrics.textStyle))
            .padding(.vertical, metrics.padding.vertical)
            .frame(maxWidth: .infinity)
            .hidden()
            .overlay {
                hosted
            }
    }
}
