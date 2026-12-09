import SwiftUI

/// Tags to read, such as a profile's interests or a product's features, wrapped onto as many lines as they need, with
/// the ones the app highlights, such as interests two people share, drawn in a tone and marked with a symbol.
///
/// ```swift
/// TagList(profile.interests, highlighted: Set(profile.interests).intersection(mine))
/// TagList(["Waterproof", "Vegan leather", "Machine washable"])
/// ```
///
/// Each tag is a ``Chip``. A highlighted tag takes the tone and symbol its ``TagListTokens`` give (the accent, and
/// two people), so it shows by its symbol as well as its colour. The tags keep their order, line by line, and a tag
/// wider than the row wraps its words. The tags are the app's words, shown as they are: localize them first.
///
/// VoiceOver reads each tag as an element, a highlighted one with "In common" after it, and the list as a container,
/// named, while any tag is highlighted, for how many are: "2 in common". The list only draws, and writes nothing to the
/// log.
///
/// Don't use it for choices people tap: a chip people turn on and off is a toggle in ``ChipToggleStyle``. Don't
/// highlight a tag by tone alone with a symbol that says nothing: keep the symbol the tokens give, or one that means
/// the same.
///
/// - Made of: a ``Chip`` for each tag, in a ``FlowStack``.
/// - Used by: an app's profiles, product details and search filters.
public struct TagList: View {
    private let tags: [String]
    private let highlighted: Set<String>

    /// Creates a list of tags.
    ///
    /// - Parameters:
    ///   - tags: The tags, in order, shown as they are.
    ///   - highlighted: The tags to highlight, such as those two people share; none by default.
    public init(_ tags: [String], highlighted: Set<String> = []) {
        self.tags = tags
        self.highlighted = highlighted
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
                        tag,
                        systemImage: tokens.resolvedHighlightSymbol,
                        tone: tokens.resolvedHighlightTone
                    )
                    .viewAccessibility(TagListLook.highlightedAccessibility)
                } else {
                    Chip(tag)
                }
            }
        }
        .viewAccessibility(TagListLook.accessibility(highlightedCount: TagListLook.highlightedCount(tags, highlighted)))
    }
}

/// What VoiceOver hears of a tag list: pure value code, which writes nothing to the log.
enum TagListLook {
    /// How many of `tags` are highlighted, each place counted.
    static func highlightedCount(_ tags: [String], _ highlighted: Set<String>) -> Int {
        tags.count { highlighted.contains($0) }
    }

    /// What VoiceOver hears of the list: a container whose tags keep their own elements, named "2 in common" while
    /// any is highlighted.
    static func accessibility(highlightedCount: Int) -> ViewAccessibility {
        guard highlightedCount > 0 else { return ViewAccessibility(element: .container) }
        return ViewAccessibility(
            element: .container,
            label: .words(.kit(LocalizedStringResource(
                "\(highlightedCount) in common",
                bundle: #bundle,
                comment: """
                    VoiceOver's name for a list of tags, such as a profile's interests, saying how many the person \
                    reading shares, such as 2 in common. The one form is for a single tag.
                    """
            )))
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
            .componentTokens(\.tagList, TagListTokens(highlightTone: .success, highlightSymbol: "star"))
    }
}
