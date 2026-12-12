import SwiftUI

extension ChipGroup where Accessory == EmptyView {
    /// Creates a chip group of which several may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Interests".
    ///   - options: The choices, in order.
    ///   - selection: The identifiers of the chosen options.
    ///   - limit: How many may be chosen at most; nil, the default, for any number.
    ///   - layout: How the chips are laid out: wrapped by default.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping
    ) {
        self.init(
            title: Text(titleKey),
            options: options,
            selection: .multiple(selection, limit: limit),
            layout: layout,
            accessory: EmptyView()
        )
    }

    /// Creates a chip group of which several may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping
    ) {
        self.init(
            title: Text(titleResource),
            options: options,
            selection: .multiple(selection, limit: limit),
            layout: layout,
            accessory: EmptyView()
        )
    }

    /// Creates a chip group of which several may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping
    ) {
        self.init(
            title: Text(title),
            options: options,
            selection: .multiple(selection, limit: limit),
            layout: layout,
            accessory: EmptyView()
        )
    }

    /// Creates a chip group of which several may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping
    ) {
        self.init(
            title: title,
            options: options,
            selection: .multiple(selection, limit: limit),
            layout: layout,
            accessory: EmptyView()
        )
    }

    /// Creates a chip group of which one may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Size".
    ///   - options: The choices, in order.
    ///   - selection: The identifier of the chosen option; nil for none.
    ///   - layout: How the chips are laid out: wrapped by default.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping
    ) {
        self.init(
            title: Text(titleKey),
            options: options,
            selection: .single(selection),
            layout: layout,
            accessory: EmptyView()
        )
    }

    /// Creates a chip group of which one may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping
    ) {
        self.init(
            title: Text(titleResource),
            options: options,
            selection: .single(selection),
            layout: layout,
            accessory: EmptyView()
        )
    }

    /// Creates a chip group of which one may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping
    ) {
        self.init(
            title: Text(title),
            options: options,
            selection: .single(selection),
            layout: layout,
            accessory: EmptyView()
        )
    }

    /// Creates a chip group of which one may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping
    ) {
        self.init(title: title, options: options, selection: .single(selection), layout: layout, accessory: EmptyView())
    }
}
