import SwiftUI

extension ResolvedTheme {
    /// The layout of parts that sit side by side, such as a price and its unit price, or a row's words and what
    /// follows them: a row aligned by `alignment`, `spacing` apart, and, at accessibility text sizes, a column at the
    /// leading edge, `stackedSpacing` apart, so no part is squeezed or cut short. The one place the kit decides it, so
    /// every component stacks at the same sizes; a view keeps its identity and state as it changes between the two.
    ///
    /// ```swift
    /// theme.sideBySideLayout(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall,
    ///                        stackedSpacing: theme.spacing.xxSmall) {
    ///     amount
    ///     unitPrice
    /// }
    /// ```
    func sideBySideLayout(
        alignment: VerticalAlignment = .center,
        spacing: CGFloat,
        stackedSpacing: CGFloat
    ) -> AnyLayout {
        stacksContent
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: stackedSpacing))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
    }
}
