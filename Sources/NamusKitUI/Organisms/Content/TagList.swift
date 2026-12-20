import SwiftUI

/// Tags to read, such as a profile's interests or a product's features, wrapped onto as many lines as they need, with
/// the ones the person reading shares, such as interests two people have in common, drawn in a tone and marked with a
/// symbol.
///
/// ```swift
/// TagList(profile.interests, highlighted: Set(profile.interests).intersection(mine))
/// TagList(["Waterproof", "Vegan leather", "Machine washable"])
/// TagList(product.features, highlighted: Set(product.features).intersection(compared.features)) { Text($0.name) }
/// ```
///
/// Each tag is a ``Chip``. A highlighted tag takes the tone and symbol its ``TagListTokens`` give (the accent, and
/// two people), so it shows by its symbol as well as its colour. The tags keep their order, line by line, and a tag
/// wider than the row wraps its words. Tags given as strings are the app's words, shown as they are: localize them
/// first. Tags of any other type are drawn by the `Text` the app makes of each, localized or formatted as it likes.
///
/// VoiceOver reads the list as a container named "Tags", with, while any tag is highlighted, how many are as its value:
/// "Tags, 2 in common"; then each tag as an element, a highlighted one with "In common" after it. The list only draws,
/// and writes nothing to the log.
///
/// A highlight always means "in common": VoiceOver reads it so. Don't use it for anything else, such as features that
/// are new. Don't use it for choices people tap: a chip people turn on and off is a toggle in ``ChipToggleStyle``.
/// Don't highlight a tag by tone alone with a symbol that says nothing: keep the symbol the tokens give, or one that
/// means the same.
///
/// - Made of: a ``Chip`` for each tag, in a ``FlowStack``.
/// - Used by: ``ProfileCard``, and an app's profiles and product comparisons.
public struct TagList<Tag: Hashable>: View {
    private let tags: [Tag]
    private let highlighted: Set<Tag>
    private let title: (Tag) -> Text

    /// Creates a list of tags of any type, each drawn by the `Text` `title` makes of it.
    ///
    /// - Parameters:
    ///   - tags: The tags, in order.
    ///   - highlighted: The tags the person reading shares, such as interests two people have in common; none by
    ///     default.
    ///   - title: The words a tag is drawn and read with.
    public init(_ tags: [Tag], highlighted: Set<Tag> = [], title: @escaping (Tag) -> Text) {
        self.tags = tags
        self.highlighted = highlighted
        self.title = title
    }

    @Environment(\.resolvedTheme) private var theme

    /// The tags.
    public var body: some View {
        let tokens = theme.components.tagList
        FlowStack {
            // A tag can appear twice, so each is identified by its place in the list.
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                if highlighted.contains(tag) {
                    Chip(
                        title(tag),
                        systemImage: tokens.resolvedHighlightSymbol,
                        tone: tokens.resolvedHighlightTone
                    )
                    .viewAccessibility(TagListLook.highlightedAccessibility)
                } else {
                    Chip(title(tag))
                }
            }
        }
        .viewAccessibility(TagListLook.accessibility(highlightedCount: TagListLook.highlightedCount(tags, highlighted)))
    }
}

extension TagList where Tag == String {
    /// Creates a list of tags shown as they are.
    ///
    /// - Parameters:
    ///   - tags: The tags, in order, shown as they are: the app localizes them first.
    ///   - highlighted: The tags the person reading shares, such as interests two people have in common; none by
    ///     default.
    public init(_ tags: [String], highlighted: Set<String> = []) {
        self.init(tags, highlighted: highlighted) { Text($0) }
    }
}

/// What VoiceOver hears of a tag list: pure value code, which writes nothing to the log.
enum TagListLook {
    /// How many of `tags` are highlighted, each place counted.
    static func highlightedCount<Tag: Hashable>(_ tags: [Tag], _ highlighted: Set<Tag>) -> Int {
        tags.count { highlighted.contains($0) }
    }

    /// "Tags": what VoiceOver calls the list.
    static var name: ViewAccessibility.Words {
        .kit(LocalizedStringResource(
            "tag-list.name",
            defaultValue: "Tags",
            bundle: #bundle,
            comment: "VoiceOver's name for a list of tags, such as a profile's interests or a product's features."
        ))
    }

    /// What VoiceOver hears of the list: a container named "Tags", whose tags keep their own elements, with "2 in
    /// common" as its value while any is highlighted.
    static func accessibility(highlightedCount: Int) -> ViewAccessibility {
        ViewAccessibility(
            element: .container,
            label: .words(name),
            value: highlightedCount > 0 ? .kit(inCommon(highlightedCount)) : nil
        )
    }

    /// "2 in common": how many of the list's tags the person reading shares.
    static func inCommon(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) in common",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a list of tags, such as a profile's interests, saying how many the person \
                reading shares, such as 2 in common. The one form is for a single tag.
                """
        )
    }

    /// What VoiceOver hears of a highlighted tag: its words, then "In common".
    static var highlightedAccessibility: ViewAccessibility {
        ViewAccessibility(
            element: .combined,
            value: .kit(LocalizedStringResource(
                "In common",
                bundle: #bundle,
                comment: "VoiceOver's value for a tag, such as an interest, that the person reading shares."
            ))
        )
    }
}

#Preview("Tag list") {
    ThemesPreview {
        TagList(["Hiking", "Jazz", "Cooking", "Travel"], highlighted: ["Jazz", "Travel"])
            .frame(width: 220)
        TagList(["Waterproof", "Vegan leather"])
        TagList(["Hiking", "Jazz"], highlighted: ["Hiking"])
            .componentTokens(\.tagList, TagListTokens(highlightTone: .success, highlightSymbol: "person.2.fill"))
    }
}
