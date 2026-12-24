import NamusKitUI
import SwiftUI

/// The samples of the components people choose and adjust with: the quantity stepper, the range slider, the chip group,
/// the filter token, the sort menu, a poll's options, suggestion chips, the hold-to-confirm button, the lists people
/// choose from, a filter's sections, a form of preferences, a window of time, a plan to pay in installments, a
/// stored balance put towards an order, and where something goes.
enum InputSample: String, CaseIterable {
    case quantityStepper
    case quantityStepperAtMinimum
    case quantityStepperUpdating
    case rangeSlider
    case rangeSliderSingle
    case chipGroup
    case chipGroupScrolling
    case chipGroupMarked
    case filterToken
    case sortMenu
    case pollOptionRow
    case pollOptionRowResults
    case suggestionChips
    case tabStrip
    case tabStripUnderline
    case holdToConfirmButton
    case choiceGroup
    case choiceGroupMultiple
    case paymentMethodRow
    case choiceGroupExpanded
    case swatchPicker
    case swatchPickerOverflow
    case swatchPickerTiles
    case filterBar
    case filterBarQuick
    case optionSearchList
    case optionSearchListSingle
    case optionSearchListGrouped
    case variantPicker
    case variantPickerMissing
    case facetSection
    case facetSectionCounts
    case facetSectionToggle
    case facetSectionRange
    case facetSectionRating
    case facetSectionSearchable
    case filterSheet
    case preferenceForm
    case bundlePicker
    case slotPicker
    case installmentPlanPicker
    case storedBalanceRow
    case storedBalanceRowUnavailable
    case variantPickerPrices
    case filterSheetPanes
    case locationPicker
    case locationPickerTurnedOff
}

/// One of the input samples, drawn with the theme above it.
struct InputSampleView: View {
    let sample: InputSample

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    static let interests = ["Hiking", "Jazz", "Cooking", "Travel", "Photography"].map {
        FilterFacet.Option(id: $0, title: Text(verbatim: $0))
    }
    static let sizes = ["S", "M", "L", "XL"].map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) }
    static let orders = [
        SortMenu.Option(id: "relevance", title: Text(verbatim: "Relevance")),
        SortMenu.Option(id: "priceAscending", title: Text(verbatim: "Price: low to high"))
    ]
    private static let rowWidth: CGFloat = 280
    static let replies = ["Is this still available?", "Can you do ₹500?", "Where can we meet?"]

    var body: some View {
        switch sample {
        case .quantityStepper:
            QuantityStepper(value: .constant(2), in: 1...10) {}
        case .quantityStepperAtMinimum:
            QuantityStepper(value: .constant(1), in: 1...10) {}
        case .quantityStepperUpdating:
            QuantityStepper(value: .constant(3), in: 1...10, isUpdating: true)
        case .rangeSlider:
            RangeSlider(
                Text(verbatim: "Price"),
                value: .constant(1_000...5_000),
                in: 0...10_000,
                step: 100,
                format: .currency(code: "INR")
            )
            .frame(width: Self.rowWidth)
        case .rangeSliderSingle:
            RangeSlider(Text(verbatim: "Distance"), value: .constant(25), in: 1...100, format: .number)
                .frame(width: Self.rowWidth)
        case .chipGroup:
            ChipGroup(
                Text(verbatim: "Interests"),
                options: Self.interests,
                selection: .constant(["Jazz", "Travel"]),
                limit: 3
            )
            .frame(width: Self.rowWidth)
        case .chipGroupScrolling:
            ChipGroup(
                Text(verbatim: "Size"),
                options: Self.sizes,
                selection: .constant("M"),
                layout: .scrolling
            )
            .frame(width: Self.rowWidth)
        case .chipGroupMarked:
            ChipGroup(Text(verbatim: "Topics"), options: Self.topics, selection: .constant(["Battery"]))
                .frame(width: Self.rowWidth)
        case .filterToken:
            FilterToken(Text(verbatim: "Red"), id: "colour.red") {}
        case .sortMenu:
            SortMenu(options: Self.orders, selection: .constant("relevance"))
        case .pollOptionRow:
            PollOptionRow(PollOption(id: "tea", title: Text(verbatim: "Tea")), total: 0, index: 0) {}
                .frame(width: Self.rowWidth)
        case .pollOptionRowResults:
            PollOptionRow(
                PollOption(id: "tea", title: Text(verbatim: "Tea"), voteCount: 4, isChosen: true),
                total: 10,
                index: 0
            ) {}
            .frame(width: Self.rowWidth)
        case .suggestionChips:
            SuggestionChips(Self.replies) { _ in }
                .frame(width: Self.rowWidth)
        case .tabStrip, .tabStripUnderline:
            TabStripSample(style: sample == .tabStrip ? .chips : .underline).frame(width: Self.rowWidth)
        case .holdToConfirmButton:
            HoldToConfirmButton(
                String("Delete account"),
                tone: .danger,
                confirmationTitle: Text(verbatim: "Delete your account?")
            ) {}
        case .choiceGroup:
            ChoiceGroup(Text(verbatim: "Delivery slot"), options: Self.slots, selection: .constant("morning")) { slot in
                Text(verbatim: slot.name)
            } disabledReason: { slot in
                slot.isFull ? Text(verbatim: "Full") : nil
            }
            .frame(width: Self.rowWidth)
        case .choiceGroupMultiple:
            ChoiceGroup(
                Text(verbatim: "What's wrong?"),
                options: Self.reasons,
                selection: .constant(["spam"])
            ) { reason in
                Text(verbatim: reason.name)
            }
            .frame(width: Self.rowWidth)
        case .paymentMethodRow:
            ChoiceGroup(Text(verbatim: "Pay with"), options: Self.methods, selection: .constant("bankApp")) { method in
                PaymentMethodRow(
                    Text(verbatim: method.name),
                    detail: method.id == "bankApp" ? Text(verbatim: "Any bank app") : nil,
                    fee: method.id == "cash" ? Price(amount: 40, currencyCode: "INR") : nil,
                    badge: method.id == "bankApp" ? Text(verbatim: "Popular") : nil
                )
            }
            .frame(width: Self.rowWidth)
        case .choiceGroupExpanded:
            Self.expandingMethods
        case .swatchPicker:
            SwatchPicker(Text(verbatim: "Colour"), options: Self.colours, selection: .constant("navy"))
                .frame(width: Self.rowWidth)
        case .swatchPickerOverflow:
            SwatchPicker(Text(verbatim: "Colour"), options: Self.colours, selection: .constant(nil), maximumShown: 2)
                .frame(width: Self.rowWidth)
        case .swatchPickerTiles:
            // Larger tiles with each option's price, in a row that scrolls.
            SwatchPicker(Text(verbatim: "Colour"), options: Self.colours, selection: .constant("navy"))
                .swatchStyle(.tile)
                .frame(width: Self.rowWidth)
        case .filterBar:
            FilterBar(selection: .constant(Self.filters), facets: Self.facets) {} sort: {
                SortMenu(options: Self.orders, selection: .constant("relevance"))
            }
            .frame(width: 360)
        case .filterBarQuick:
            // The price and the rating as quick chips, each titled by its choice: the range in the compact form, the
            // rating after a star; the languages chosen as a token after them.
            FilterBar(
                selection: .constant(Self.facetChoices),
                facets: Self.quickFacets,
                quickFacets: [Self.price.id, Self.rating.id],
                onShowFilters: {},
                onShowFacet: { _ in }
            )
            .frame(width: 360)
        case .optionSearchList:
            OptionSearchList(
                Text(verbatim: "Mother tongue"),
                options: Self.languages,
                selection: .constant(["hindi", "tamil"]),
                limit: 3
            )
            .frame(width: 320, height: 400)
        case .optionSearchListSingle:
            OptionSearchList(Text(verbatim: "Country"), options: Self.countries, selection: .constant("india"))
                .frame(width: 320, height: 320)
        case .optionSearchListGrouped:
            Self.groupedCountries
        case .variantPicker:
            VariantPickerSample()
                .frame(width: Self.rowWidth)
        case .variantPickerMissing:
            // After a tap on "Add to cart" with a colour and no size.
            VariantPicker(Self.variants, selection: .constant(["colour": "navy"]), showsMissing: true) { _ in }
                .frame(width: Self.rowWidth)
        case .facetSection:
            FacetSection(Self.facets[0], selection: .constant(Self.filters))
                .frame(width: Self.rowWidth)
        case .facetSectionCounts:
            FacetSection(Self.fabric, selection: .constant(FilterSelection()))
                .frame(width: Self.rowWidth)
        case .facetSectionToggle:
            FacetSection(Self.facets[1], selection: .constant(Self.filters))
                .frame(width: Self.rowWidth)
        case .facetSectionRange:
            FacetSection(Self.price, selection: .constant(Self.facetChoices))
                .frame(width: Self.rowWidth)
        case .facetSectionRating:
            FacetSection(Self.rating, selection: .constant(Self.facetChoices))
                .frame(width: Self.rowWidth)
        case .facetSectionSearchable:
            // Its row pushes the list in the stack around it, as a filters sheet's would.
            NavigationStack {
                FacetSection(Self.language, selection: .constant(Self.facetChoices))
            }
            .frame(width: Self.rowWidth, height: 160)
        case .filterSheet:
            FilterSheet([Self.rating, Self.price], selection: .constant(Self.facetChoices), resultCount: 128) {}
                .frame(width: Self.rowWidth, height: 520)
        case .preferenceForm:
            Self.preferenceForm
        case .bundlePicker:
            BundlePickerSample()
        case .slotPicker:
            SlotPicker(String("Delivery slot"), slots: Self.windows, selection: .constant("sat-noon"))
                .environment(\.timeZone, Self.windowsTimeZone)
                .frame(width: Self.sectionWidth)
        case .installmentPlanPicker:
            InstallmentPlanPicker(String("Pay in installments"), plans: Self.plans, selection: .constant("3"))
                .frame(width: Self.sectionWidth)
        case .storedBalanceRow:
            // A gift card's balance put towards the order: what it pays, and what's left to pay another way.
            StoredBalanceRow(
                Text(verbatim: "Gift card balance"),
                available: Text(verbatim: "₹500 available"),
                applied: Text(verbatim: "₹200 applied"),
                remainder: Text(verbatim: "Pay ₹300 another way"),
                isOn: .constant(true)
            )
            .frame(width: Self.sectionWidth)
        case .storedBalanceRowUnavailable:
            // Store credit this order can't use, with the app's reason under it.
            StoredBalanceRow(
                Text(verbatim: "Store credit"),
                available: Text(verbatim: "₹80 available"),
                isOn: .constant(false),
                unavailableReason: Text(verbatim: "Can't be used with pay on delivery")
            )
            .frame(width: Self.sectionWidth)
        case .variantPickerPrices:
            // A phone's storage: one at the phone's price, one dearer and on sale, chosen, and one out of stock.
            VariantPicker([Self.storage], selection: .constant(["storage": "256"]))
                .frame(width: Self.sectionWidth)
        case .filterSheetPanes:
            Self.filterSheetPanes
        case .locationPicker:
            Self.locationPicker(status: .authorized)
        case .locationPickerTurnedOff:
            // The person said no to their location: the section says where to turn it on.
            Self.locationPicker(status: .denied)
        }
    }

    /// An option of the choice group samples: an identifier, its name, and whether it's full.
    struct Choice: Identifiable {
        let id: String
        let name: String
        var isFull = false
    }

    static let slots = [
        Choice(id: "morning", name: "Morning, 9 to 12"),
        Choice(id: "evening", name: "Evening, 6 to 9", isFull: true)
    ]
    static let reasons = [Choice(id: "spam", name: "Spam"), Choice(id: "abuse", name: "Abuse")]
    static let methods = [Choice(id: "bankApp", name: "Bank app"), Choice(id: "cash", name: "Cash on delivery")]
    /// A shirt's colours and sizes, the large size with two left.
    static var variants: [VariantDimension] {
        [
            VariantDimension(
                id: "colour",
                title: Text(verbatim: "Colour"),
                options: colours.map { colour in
                    VariantDimension.Option(
                        id: colour.id,
                        name: colour.name,
                        swatch: colour.fill,
                        stock: colour.isAvailable ? .inStock : .outOfStock
                    )
                }
            ),
            VariantDimension(
                id: "size",
                title: Text(verbatim: "Size"),
                options: sizes.map { size in
                    VariantDimension.Option(
                        id: size.id,
                        name: size.title,
                        stock: size.id == "L" ? .limited(remaining: 2) : .inStock
                    )
                },
                offersSizeChart: true
            )
        ]
    }
    static let colours = [
        SwatchPicker.Option(
            id: "navy",
            name: Text(verbatim: "Navy"),
            fill: .color(Color(red: 0.1, green: 0.2, blue: 0.45)),
            price: Price(amount: 999, currencyCode: "INR")
        ),
        SwatchPicker.Option(
            id: "olive",
            name: Text(verbatim: "Olive"),
            fill: .color(Color(red: 0.5, green: 0.5, blue: 0.2)),
            isAvailable: false,
            price: Price(amount: 999, currencyCode: "INR")
        ),
        SwatchPicker.Option(
            id: "rust",
            name: Text(verbatim: "Rust"),
            fill: .color(Color(red: 0.7, green: 0.3, blue: 0.1)),
            price: Price(amount: 1_099, currencyCode: "INR")
        )
    ]
    static let facets = [
        FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
            FilterFacet.Option(id: "red", title: Text(verbatim: "Red")),
            FilterFacet.Option(id: "blue", title: Text(verbatim: "Blue"))
        ], allowsMultiple: true)),
        FilterFacet(id: "delivery", title: Text(verbatim: "Pay on delivery"), kind: .toggle)
    ]
    static let languages = [
        FilterFacet.Option(id: "any", title: Text(verbatim: "Doesn't matter"), isExclusive: true),
        FilterFacet.Option(id: "hindi", title: Text(verbatim: "Hindi"), searchTerms: ["Hindi", "हिन्दी"]),
        FilterFacet.Option(id: "tamil", title: Text(verbatim: "Tamil"), count: 120, searchTerms: ["Tamil", "தமிழ்"]),
        FilterFacet.Option(id: "telugu", title: Text(verbatim: "Telugu"), searchTerms: ["Telugu", "తెలుగు"]),
        FilterFacet.Option(id: "konkani", title: Text(verbatim: "Konkani"), isEnabled: false, searchTerms: ["Konkani"])
    ]
    static let countries = [
        FilterFacet.Option(id: "bangladesh", title: Text(verbatim: "Bangladesh"), searchTerms: ["Bangladesh"]),
        FilterFacet.Option(id: "india", title: Text(verbatim: "India"), searchTerms: ["India", "भारत"]),
        FilterFacet.Option(id: "nepal", title: Text(verbatim: "Nepal"), searchTerms: ["Nepal"])
    ]
    static let price = FilterFacet(
        id: "price",
        title: Text(verbatim: "Price"),
        kind: .range(0...10_000, step: 500, format: .currency(code: "INR"))
    )
    static let rating = FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating())
    static let language = FilterFacet(
        id: "language",
        title: Text(verbatim: "Mother tongue"),
        kind: .options(languages, allowsMultiple: true, isSearchable: true)
    )
    /// The price, the rating and the languages, the first two of which a filter bar can offer as quick chips.
    static let quickFacets = [price, rating, language]
    /// A price range, four stars and up, and two languages chosen.
    static var facetChoices: FilterSelection {
        var selection = FilterSelection()
        selection.set(.range(1_000...5_000), for: price)
        selection.set(.minimumRating(4), for: rating)
        selection.set(.options(["hindi", "tamil"]), for: language)
        return selection
    }
    static var filters: FilterSelection {
        var selection = FilterSelection()
        selection.set(.options(["red"]), for: facets[0])
        selection.set(.toggledOn, for: facets[1])
        return selection
    }
}

extension InputSampleView {
    /// A product's review topics, each marked with what reviewers felt about it but the last.
    static let topics = [
        topic("Battery", count: 128, symbol: "hand.thumbsup.fill", tone: .success, feeling: "Mostly positive"),
        topic("Camera", count: 64, symbol: "hand.raised.fill", tone: .warning, feeling: "Mixed"),
        topic("Heating", count: 21, symbol: "hand.thumbsdown.fill", tone: .danger, feeling: "Mostly negative"),
        FilterFacet.Option(id: "Design", title: Text(verbatim: "Design"), count: 40)
    ]

    /// A review topic called `title`, marked with what reviewers felt about it: `symbol` in `tone`, read as `feeling`.
    private static func topic(
        _ title: String,
        count: Int,
        symbol: String,
        tone: Tone,
        feeling: String
    ) -> FilterFacet.Option {
        FilterFacet.Option(
            id: title,
            title: Text(verbatim: title),
            count: count,
            mark: FilterFacet.OptionMark(systemImage: symbol, tone: tone, accessibilityLabel: Text(verbatim: feeling))
        )
    }

    /// A form of preferences over the rating and the price, with the rating a must.
    static var preferenceForm: some View {
        PreferenceForm(
            [rating, price],
            selection: .constant(facetChoices),
            mustMatch: .constant([rating.id])
        ) {}
        .frame(width: rowWidth, height: 560)
    }

    /// The countries under their first letters, with an index of the letters.
    static var groupedCountries: some View {
        let lettered = countries.map { country in
            var country = country
            let letter = Text(verbatim: country.id.prefix(1).uppercased())
            country.group = FilterFacet.OptionGroup(letter, indexTitle: letter)
            return country
        }
        return OptionSearchList(Text(verbatim: "Country"), options: lettered, selection: .constant(nil))
            .frame(width: 320, height: 420)
    }
}

/// A variant picker whose choices change what it shows, as an app's state would.
private struct VariantPickerSample: View {
    @State private var selection = ["colour": "navy", "size": "L"]

    var body: some View {
        VariantPicker(InputSampleView.variants, selection: $selection) { _ in }
    }
}

/// The bundle picker's sample: a kurta with three suggestions to add with it, none chosen yet and one sold out, its
/// photos loaded by the gallery's loader and its total worked out as an app would.
private struct BundlePickerSample: View {
    @State private var chosen: Set<ProductSummary.ID> = []
    @State private var loader = SampleImageLoader()

    /// The kurta a person is looking at.
    static let item = SampleShop.products[0].summary
    /// A tote, a scarf, and socks that are sold out.
    static let suggestions: [ProductSummary] = {
        var socks = SampleShop.products[5]
        socks.stock = .outOfStock
        return [SampleShop.products[2].summary, SampleShop.products[3].summary, socks.summary]
    }()

    var body: some View {
        let bundle = [Self.item] + Self.suggestions.filter { chosen.contains($0.id) && $0.stock.isAvailable }
        let total = bundle.compactMap(\.price?.single?.amount).reduce(0, +)
        BundlePicker(
            String("Frequently bought together"),
            item: Self.item,
            suggestions: Self.suggestions,
            chosen: $chosen,
            total: Text(verbatim: "Total " + total.formatted(.currency(code: SampleShop.currency))),
            actionTitle: Text(verbatim: "Add \(bundle.count) to cart")
        ) {}
        .imageLoader(loader)
        .frame(width: InputSampleView.sectionWidth)
    }
}

extension InputSampleView {
    /// Fabrics, each with how many results it has, the one with none disabled.
    static let fabric = FilterFacet(id: "fabric", title: Text(verbatim: "Fabric"), kind: .options([
        FilterFacet.Option(id: "cotton", title: Text(verbatim: "Cotton"), count: 128),
        FilterFacet.Option(id: "linen", title: Text(verbatim: "Linen"), count: 42),
        FilterFacet.Option(id: "silk", title: Text(verbatim: "Silk"), count: 0, isEnabled: false)
    ], allowsMultiple: true))

    /// Ways to pay with the bank app chosen, its field for the person's payment ID open under it; cash opens nothing.
    static var expandingMethods: some View {
        ChoiceGroup(Text(verbatim: "Pay with"), options: methods, selection: .constant("bankApp")) { method in
            PaymentMethodRow(Text(verbatim: method.name))
        }
        .expandedContent { method in
            method.id == "bankApp"
                ? TextField(text: .constant("")) { Text(verbatim: "Payment ID") }.fieldSurface()
                : nil
        }
        .frame(width: rowWidth)
    }
}

extension InputSampleView {
    /// A shop's sections, in order.
    static let tabs = ["All", "Fruit", "Vegetables", "Dairy", "Bakery", "Snacks"]

    /// What's new in the sections: twelve in "Fruit", and no count on the others.
    static let newCounts = [tabs[1]: 12]
}

/// A row of tabs whose choice moves as a person chooses, as an app's state would.
private struct TabStripSample: View {
    let style: TabStrip<String>.Style
    @State private var chosen = InputSampleView.tabs[1]

    var body: some View {
        TabStrip(selection: $chosen, tabs: InputSampleView.tabs, style: style, counts: InputSampleView.newCounts) {
            Text(verbatim: $0)
        }
    }
}
