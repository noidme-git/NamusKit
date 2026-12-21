import SwiftUI

/// The ways to make a choice group, titled by a localized string, a resource, a string shown as it is, or a `Text`: of
/// one row chosen, or of several.
extension ChoiceGroup where Accessory == EmptyView, Expansion == EmptyView {
    /// Creates a group of which one row may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Pay with".
    ///   - options: The app's options, in order, one row each.
    ///   - selection: The identifier of the chosen option; nil for none.
    ///   - row: The content of an option's row.
    ///   - disabledReason: Why an option can't be chosen now, such as "Not available for this order"; nil, the default
    ///     for every option, where it can be.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [Option],
        selection: Binding<Option.ID?>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) {
        self.init(Text(titleKey), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which one row may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [Option],
        selection: Binding<Option.ID?>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) {
        self.init(Text(titleResource), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which one row may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [Option],
        selection: Binding<Option.ID?>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) {
        self.init(Text(title), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which one row may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [Option],
        selection: Binding<Option.ID?>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) {
        self.init(
            title: title,
            options: options,
            selection: .single(selection),
            row: row,
            disabledReason: disabledReason
        )
    }

    /// Creates a group of which several rows may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "What's wrong?".
    ///   - options: The app's options, in order, one row each.
    ///   - selection: The identifiers of the chosen options.
    ///   - row: The content of an option's row.
    ///   - disabledReason: Why an option can't be chosen now; nil, the default for every option, where it can be.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [Option],
        selection: Binding<Set<Option.ID>>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) {
        self.init(Text(titleKey), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which several rows may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [Option],
        selection: Binding<Set<Option.ID>>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) {
        self.init(Text(titleResource), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which several rows may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [Option],
        selection: Binding<Set<Option.ID>>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) {
        self.init(Text(title), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which several rows may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [Option],
        selection: Binding<Set<Option.ID>>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) {
        self.init(
            title: title,
            options: options,
            selection: .multiple(selection, limit: nil),
            row: row,
            disabledReason: disabledReason
        )
    }
}
