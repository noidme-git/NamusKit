import NamusKitCore
import SwiftUI

/// One facet of the app's filters or preferences, to choose in: the facet's title as a heading, with Clear while it
/// has a choice, over the control its kind takes.
///
/// It edits the app's ``FilterSelection`` in `facet` alone, by the selection's own rules, so what it writes always
/// fits the facet. Options show as a ``ChipGroup``, one or several chosen by the kit's one rule for options; a list
/// too long for chips (``FilterFacet/Kind/options(_:allowsMultiple:isSearchable:)`` with `isSearchable`) shows as a
/// row that says what's chosen and opens an ``OptionSearchList`` inside the navigation stack around it. A range shows
/// as a ``RangeSlider`` over the facet's bounds and steps, its values written as the facet's format says: money as the
/// kit writes prices, a length in the locale's units. A least rating shows as a ``ChoiceGroup`` of ratings from just
/// below the top down to one, each "4 and up". A toggle facet is one switch, named by the facet, with no heading.
///
/// ```swift
/// ForEach(facets) { facet in
///     FacetSection(facet, selection: $filters)
/// }
/// ```
///
/// Put it in a `NavigationStack`, as a filters sheet has, where a facet is searchable: its row pushes the list, with
/// the system's Back button to return, so a sheet never opens over the sheet it's in.
///
/// - States: unfiltered or chosen; options the app disabled; a searchable list's choice as None, the option or a
///   count.
/// - Interactions: the control's own; Clear clears the facet.
///
/// VoiceOver reads the facet's title as a heading, so the headings rotor moves from facet to facet, then Clear while
/// there's a choice, then the control, named by the facet: the chips as a group, the slider's thumbs as "Price,
/// minimum" and "Price, maximum", the ratings as a group, the searchable row as one button, the facet's title then
/// what's chosen. Every part mirrors in right-to-left languages and wraps or stacks at the largest text sizes, as its
/// parts do. Its spacing comes from ``FacetSectionTokens``.
///
/// It writes to the log under "ui.facet-section": at debug each change of the facet's choice, a range's once a
/// person's move of its slider settles rather than at each step of a drag; at info Clear, and each turn of a toggle
/// facet's switch, with whether it's on; and at notice the searchable list showing and going; each with the facet's
/// identifier redacted. Never a title, an option or a value. Its parts write their own: the chips, slider, ratings and
/// list their taps, the heading its Clear.
///
/// Don't use it to show what's applied above results: that's a ``FilterBar``.
///
/// - Made of: a ``SectionHeader`` with its Clear; a ``ChipGroup``, a ``RangeSlider``, a ``ChoiceGroup`` of
///   ``RatingIndicator``s, or a `NavigationLink` to an ``OptionSearchList``; or a `Toggle`.
/// - Used by: an app's filters and preferences.
public struct FacetSection: View {
    private let facet: FilterFacet
    @Binding private var selection: FilterSelection

    /// Creates a section that edits `facet` in `selection`.
    ///
    /// - Parameters:
    ///   - facet: The facet to choose in, with its title, kind and options.
    ///   - selection: The app's selection, of which the section changes only `facet`'s choice.
    public init(_ facet: FilterFacet, selection: Binding<FilterSelection>) {
        self.facet = facet
        _selection = selection
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The section.
    public var body: some View {
        let metrics = FacetSectionMetrics(theme.components.facetSection, in: theme)
        let choice = selection.choice(for: facet)
        Group {
            if case .toggle = facet.kind {
                Toggle(isOn: FacetSectionLook.isOn($selection, facet: facet, events: FacetSectionEvents(log: log))) {
                    facet.title
                        .textRole(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .textMarkRoom()
            } else {
                VStack(alignment: .leading, spacing: metrics.spacing) {
                    header(hasChoice: choice != nil)
                    control
                }
            }
        }
        .onChange(of: choice) { _, _ in
            // A range's choice changes with each step of a drag; its slider says once the person settles it.
            guard FacetSectionLook.writesEachChange(of: facet) else { return }
            FacetSectionEvents(log: log).changed(facetID: facet.id)
        }
    }

    /// The facet's title as a heading, with Clear while the facet has a choice.
    @ViewBuilder
    private func header(hasChoice: Bool) -> some View {
        if hasChoice {
            SectionHeader(facet.title, actionTitle: Text(KitWords.clear)) {
                FacetSectionLook.clear($selection, facet: facet, events: FacetSectionEvents(log: log))
            }
        } else {
            SectionHeader(facet.title)
        }
    }

    /// The control the facet's kind takes, named by the facet, whose title the heading shows.
    @ViewBuilder private var control: some View {
        switch facet.kind {
        case let .options(options, allowsMultiple, isSearchable) where isSearchable:
            FacetListLink(facet: facet, options: options, allowsMultiple: allowsMultiple, selection: $selection)
        case let .options(options, allowsMultiple, _):
            ChipGroup(
                title: facet.title,
                options: options,
                selection: allowsMultiple
                    ? .multiple(FacetSectionLook.chosenOptions($selection, facet: facet), limit: nil)
                    : .single(FacetSectionLook.chosenOption($selection, facet: facet)),
                layout: .wrapping,
                accessory: EmptyView(),
                showsTitle: false
            )
        case let .range(bounds, step, format):
            RangeSlider(
                title: facet.title,
                selection: .range(
                    FacetSectionLook.span($selection, facet: facet, bounds: bounds, step: step, format: format)
                ),
                bounds: FacetSectionLook.double(bounds.lowerBound)...FacetSectionLook.double(bounds.upperBound),
                step: step.map(FacetSectionLook.double) ?? 0,
                format: FacetValueStyle(format),
                spokenFormat: FacetValueStyle(format, reading: .spoken),
                showsTitle: false,
                onAdjusted: { FacetSectionEvents(log: log).changed(facetID: facet.id) }
            )
        case .minimumRating(let maximum):
            ChoiceGroup(
                title: facet.title,
                options: FacetSectionLook.ratings(maximum: maximum).map(FacetRating.init),
                selection: .single(FacetSectionLook.minimumRating($selection, facet: facet)),
                row: { rating in FacetRatingRow(rating: rating.id, maximum: maximum) },
                disabledReason: { _ in nil },
                showsTitle: false
            )
        case .toggle:
            EmptyView()
        }
    }
}

/// A least rating a rating facet offers, as a choice group's option.
struct FacetRating: Identifiable {
    /// The least rating, such as 4 for "4 and up".
    let id: Int
}

/// A least rating's row: the symbols filled to it, which VoiceOver skips, then "4 and up".
private struct FacetRatingRow: View {
    let rating: Int
    let maximum: Int

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.small) {
            RatingIndicator(RatingSummary(average: Double(rating), count: 1, maximum: maximum), style: .symbols)
                .viewAccessibility(.hidden)
            Text(FacetSectionLook.andUpWords(rating))
                .textRole(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A searchable facet's row: what's chosen, None, the option's title or how many, which pushes the facet's long list
/// to search and choose in; read as one button, the facet's title then what's chosen.
private struct FacetListLink: View {
    let facet: FilterFacet
    let options: [FilterFacet.Option]
    let allowsMultiple: Bool
    @Binding var selection: FilterSelection

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let summary = FacetSectionLook.summary(
            chosen: FacetSectionLook.chosenOptions($selection, facet: facet).wrappedValue,
            options: options
        )
        NavigationLink {
            FacetOptionList(facet: facet, options: options, allowsMultiple: allowsMultiple, selection: $selection)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.small) {
                summary.text
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Icon(systemImage: "chevron.forward", textStyle: .body)
            }
            .padding(theme.spacing.medium)
            .frame(minHeight: theme.density.minimumRowHeight)
            .contentShape(.rect)
            .surface(.card, isInteractive: true)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.shape(for: .card)))
        .viewAccessibility(FacetSectionLook.listAccessibility(title: facet.title, summary: summary))
    }
}

/// A searchable facet's long list, pushed by its row: choosing into the facet as chips would, and written to the log
/// as it shows and goes.
struct FacetOptionList: View {
    let facet: FilterFacet
    let options: [FilterFacet.Option]
    let allowsMultiple: Bool
    @Binding var selection: FilterSelection

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        list
            .padding(theme.spacing.medium)
            .onAppear { FacetSectionEvents(log: log).listShown(facetID: facet.id) }
            .onDisappear { FacetSectionEvents(log: log).listDismissed(facetID: facet.id) }
    }

    @ViewBuilder private var list: some View {
        if allowsMultiple {
            OptionSearchList(
                title: facet.title,
                options: options,
                selection: .multiple(FacetSectionLook.chosenOptions($selection, facet: facet), limit: nil)
            )
        } else {
            OptionSearchList(
                title: facet.title,
                options: options,
                selection: .single(FacetSectionLook.chosenOption($selection, facet: facet))
            )
        }
    }
}

#Preview("Facet section") {
    @Previewable @State var selection = FilterSelection()
    let facets = [
        FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
            FilterFacet.Option(id: "navy", title: Text(verbatim: "Navy")),
            FilterFacet.Option(id: "olive", title: Text(verbatim: "Olive"), isEnabled: false)
        ], allowsMultiple: true)),
        FilterFacet(id: "price", title: Text(verbatim: "Price"), kind: .range(0...5_000, step: 100,
            format: .currency(code: "INR"))),
        FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating()),
        FilterFacet(id: "cod", title: Text(verbatim: "Pay on delivery"), kind: .toggle)
    ]
    ThemesPreview {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(facets) { facet in
                        FacetSection(facet, selection: $selection)
                    }
                }
                .padding()
            }
        }
        .frame(width: 360, height: 640)
    }
}
