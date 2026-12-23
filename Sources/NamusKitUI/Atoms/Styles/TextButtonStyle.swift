import SwiftUI

/// A button drawn as its words alone, in a tone: an action inside content, such as "See all" beside a section's title
/// or "Read more" under a description.
///
/// ```swift
/// Button("See All") { showAll() }
///     .buttonStyle(TextButtonStyle())
/// Button("Report a Problem") { report() }
///     .buttonStyle(TextButtonStyle(tone: .danger))
/// ```
///
/// The words are in the control-label look at the subheadline size, in the tone's text colour, which reads on every
/// surface; a destructive role draws them in danger. Disabled, they turn to the secondary text colour, as every
/// borderless kit button does. With Button Shapes on, a line in their colour runs under them, so they show they're a
/// button by more than colour. Pressed, they dim without settling. The button shows the theme's focus ring in its small
/// controls' shape, takes taps over at least ``HitArea/minimumSize`` in each direction, and wraps its words rather than
/// cutting them short.
///
/// VoiceOver reads the button as the system does, by its words, as a button, and Voice Control answers to them. The
/// style only draws, and writes nothing to the log: the button's action writes what it does. Don't use it for a
/// screen's main action, which is ``PrimaryButtonStyle``'s, or for an action that needs a shape to be found, which is
/// ``SecondaryButtonStyle``'s.
///
/// - Made of: the label in the control-label text look and the tone's text colour, the theme's focus ring and press.
/// - Used by: ``Banner``'s actions, ``CartRow``'s buttons, ``CompletenessCard``'s next step, ``CooldownButton``,
///   ``DeliveryCheck``'s Change, ``ExpandableText``, ``FilterBar``'s Clear all, ``Footnote``'s buttons,
///   ``FormTemplate``'s and ``StepFlowTemplate``'s summaries of what to fix, ``InlineNotice``'s action,
///   ``LocationCard``'s Stop sharing,
///   ``OptionSearchList``'s and ``PeoplePicker``'s Clear all, ``PhoneField``'s calling code,
///   ``PollCard``'s View votes, ``ReviewRow``'s Report, ``SectionHeader``, ``ShareCodeTemplate``'s reset,
///   ``GeneratedAnswerCard``'s ratings in words,
///   ``SharedContactCard``'s actions,
///   ``OfferCard``'s answers,
///   ``Shelf``'s Try Again,
///   ``GridTemplate``'s and ``ListTemplate``'s Try Again for more, in the row ``ConversationTemplate`` shares,
///   ``RailSplit``'s Try Again,
///   ``PromotionList``'s View terms,
///   ``LocationPicker``'s Open Settings,
///   ``QuestionAnswerRow``'s See all, Answer and Report,
///   ``SheetTemplate``'s Close,
///   ``ShipmentTimeline``'s help,
///   ``OrderRow``'s actions,
///   ``StatusTimeline``'s Show all,
///   ``TipCardStyle``'s actions,
///   ``VariantPicker``'s size chart, and an app's actions inside content.
public struct TextButtonStyle: ButtonStyle {
    private let tone: Tone

    /// Creates the style in `tone`: the accent by default.
    public init(tone: Tone = .accent) {
        self.tone = tone
    }

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        TextButtonChrome(configuration: configuration, tone: tone)
    }
}

#Preview("Text button style") {
    ThemesPreview {
        VStack(alignment: .leading) {
            Button(String("See all")) {}
                .buttonStyle(TextButtonStyle())
            Button(String("See all")) {}
                .buttonStyle(TextButtonStyle())
                .disabled(true)
        }
    }
}
