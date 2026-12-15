import SwiftUI

/// The samples of the kit's templates, each a phone's screen: a list with its filters and sections, loading and
/// offline; a list with nothing in it; a grid of cards, and loading; a detail screen with its media and sections; a
/// flow of steps on its second step, with its progress and bar; a contact's info page; and a settings page.
enum TemplateSample: String, CaseIterable {
    case listTemplate
    case listTemplateLoading
    case listTemplateOffline
    case listTemplateEmpty
    case gridTemplate
    case gridTemplateLoading
    case detailTemplate
    case stepFlowTemplate
    case infoTemplate
    case settingsTemplate
}

/// One of the template samples, drawn a phone's width with the theme above it.
struct TemplateSampleView: View {
    let sample: TemplateSample

    private static let width: CGFloat = 358
    private static let height: CGFloat = 520
    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the offline sample draws the same each time.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    var body: some View {
        switch sample {
        case .listTemplate:
            ListTemplate {
                orders
            } filters: {
                Text(verbatim: "All orders · Last 30 days")
            }
            .frame(width: Self.width, height: Self.height)
        case .listTemplateLoading:
            ListTemplate(phase: .loading) {
                orders
            }
            .frame(width: Self.width, height: Self.height)
        case .listTemplateOffline:
            ListTemplate(phase: .offline(lastUpdated: Self.moment)) {
                orders
            }
            .frame(width: Self.width, height: Self.height)
        case .listTemplateEmpty:
            ListTemplate(phase: .empty) {
                orders
            } empty: {
                EmptyState(
                    Text(verbatim: "No orders yet"),
                    systemImage: "shippingbox",
                    description: Text(verbatim: "Orders you place appear here.")
                )
            }
            .frame(width: Self.width, height: Self.height)
        case .gridTemplate:
            GridTemplate {
                cards
            } header: {
                Text(verbatim: "24 results")
            }
            .frame(width: Self.width, height: Self.height)
        case .gridTemplateLoading:
            GridTemplate(phase: .loading) {
                cards
            }
            .frame(width: Self.width, height: Self.height)
        case .detailTemplate:
            DetailTemplate {
                Section {
                    ListRow(Text(verbatim: "Material"), trailing: { Text(verbatim: "Cotton") })
                    ListRow(Text(verbatim: "Fit"), trailing: { Text(verbatim: "Regular") })
                } header: {
                    Text(verbatim: "Details")
                }
                Section {
                    ListRow(Text(verbatim: "Delivery by Thursday"))
                } header: {
                    Text(verbatim: "Delivery")
                }
            } media: {
                Color.clear
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .surface(.card)
            } header: {
                Text(verbatim: "Linen shirt")
            }
            .frame(width: Self.width, height: Self.height)
        case .stepFlowTemplate:
            StepFlowTemplate(step: .constant(1), count: 3) {
                ListRow(Text(verbatim: "Home"), subtitle: Text(verbatim: "12 Park Street, Kolkata"))
            } progress: {
                StepProgress(ProgressSampleView.checkout(failing: false))
            } summary: {
                ListRow(Text(verbatim: "2 items"), trailing: { Text(verbatim: "₹1,240") })
            } summaryLabel: {
                Text(verbatim: "Order total ₹1,240")
            } bar: { flow in
                ActionBar(primary: BarAction(Text(verbatim: "Continue")) { flow.next() })
            }
            .frame(width: Self.width, height: Self.height)
        case .infoTemplate, .settingsTemplate:
            pageSample
                .frame(width: Self.width, height: Self.height)
        }
    }

    /// The samples of the templates that draw the app's sections.
    @ViewBuilder
    private var pageSample: some View {
        switch sample {
        case .infoTemplate:
            InfoTemplate(String("Asha Rao"), subtitle: Text(verbatim: "Available")) {
                Section {
                    ListRow(Text(verbatim: "Mute notifications"), trailing: { Text(verbatim: "Off") })
                    ListRow(Text(verbatim: "Disappearing messages"), trailing: { Text(verbatim: "Off") })
                }
            } photo: {
                Avatar("Asha Rao", size: .extraLarge)
            } identifier: {
                CopyableText("@asha.rao")
            } actions: {
                ActionTile(Text(verbatim: "Message"), systemImage: "message.fill") {}
                ActionTile(Text(verbatim: "Audio"), systemImage: "phone.fill") {}
                ActionTile(Text(verbatim: "Video"), systemImage: "video.fill") {}
            } destructive: {
                Button(role: .destructive) {} label: { Text(verbatim: "Block Asha Rao") }
            }
        case .settingsTemplate:
            SettingsTemplate {
                Section {
                    ListRow(Text(verbatim: "Notifications")) {
                        IconTile(Icon(systemImage: "bell.badge.fill"), fill: .danger)
                    }
                    ListRow(Text(verbatim: "Privacy")) {
                        IconTile(Icon(systemImage: "hand.raised.fill"), fill: .accent)
                    }
                }
                Section {
                    Toggle(isOn: .constant(true)) { ListRow(Text(verbatim: "Read receipts")) }
                } footer: {
                    Text(verbatim: "Turn off to keep others from seeing when you've read their messages.")
                }
            } header: {
                ListRow(Text(verbatim: "Asha Rao"), subtitle: Text(verbatim: "Available")) {
                    Avatar("Asha Rao", size: .large)
                }
            }
        case .listTemplate, .listTemplateLoading, .listTemplateOffline, .listTemplateEmpty, .gridTemplate,
             .gridTemplateLoading, .detailTemplate, .stepFlowTemplate:
            // Drawn by the body itself.
            EmptyView()
        }
    }

    /// Two days of orders, each a section of rows.
    @ViewBuilder
    private var orders: some View {
        Section {
            ListRow(Text(verbatim: "Linen shirt"), subtitle: Text(verbatim: "Delivered"))
            ListRow(Text(verbatim: "Desk lamp"), subtitle: Text(verbatim: "On the way"))
        } header: {
            Text(verbatim: "Today")
        }
        Section {
            ListRow(Text(verbatim: "Running shoes"), subtitle: Text(verbatim: "Delivered"))
        } header: {
            Text(verbatim: "Last week")
        }
    }

    /// Four cards, each a picture's place on the theme's card surface over its name.
    private var cards: some View {
        ForEach(["Linen shirt", "Desk lamp", "Running shoes", "Water bottle"], id: \.self) { name in
            VStack(alignment: .leading) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .surface(.card)
                Text(verbatim: name)
            }
        }
    }
}
