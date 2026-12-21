import SwiftUI

/// The samples of the kit's templates, each a phone's screen: a list with its filters and sections, loading and
/// offline; a list with nothing in it; a grid of cards, and loading; a detail screen with its media and sections; a
/// flow of steps on its second step, with its progress and bar; a contact's info page; a settings page; a form with a
/// field in error; a search, with results and before anything is typed; an order's outcome; a sign-in; a call; a deck
/// of cards; a conversation; an onboarding's first page; an app's lock; a code to share; photos about to be sent; a
/// place to send; a sheet of choices with its bar; a shop's aisles beside what the chosen one holds; a camera
/// scanning; a stream that's on now; an order's progress on the lock screen; a grid with a banner above its cards, a
/// row across it and its end row; and a grid whose request for more failed, with Try Again after its cards.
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
    case formTemplate
    case searchTemplate
    case searchTemplateIdle
    case outcomeTemplate
    case signInTemplate
    case callTemplate
    case discoveryTemplate
    case conversationTemplate
    case onboardingTemplate
    case lockTemplate
    case shareCodeTemplate
    case mediaSendTemplate
    case placePickerTemplate
    case sheetTemplate
    case categoryBrowserTemplate
    case cameraTemplate
    case liveStreamTemplate
    case liveProgressTemplate
    case gridTemplateModules
    case gridTemplatePageFailed
}

/// The fields of the form sample.
private enum TemplateSampleField: Hashable {
    case name, email
}

/// One of the template samples, drawn a phone's width with the theme above it.
struct TemplateSampleView: View {
    let sample: TemplateSample

    @FocusState private var focus: TemplateSampleField?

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
        case .gridTemplateModules:
            gridWithModules
                .frame(width: Self.width, height: Self.height)
        case .gridTemplatePageFailed:
            // A request for more failed before the drawing, as it would have offline: Try Again after the cards.
            GridTemplate(failedRequest: 1, loadMore: {}, items: { cards })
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
        case .infoTemplate, .settingsTemplate, .formTemplate, .searchTemplate, .searchTemplateIdle:
            pageSample
                .frame(width: Self.width, height: Self.height)
        case .outcomeTemplate, .signInTemplate, .callTemplate, .discoveryTemplate, .conversationTemplate:
            screenSample
                .frame(width: Self.width, height: Self.height)
        case .onboardingTemplate, .lockTemplate, .shareCodeTemplate, .mediaSendTemplate, .placePickerTemplate:
            utilitySample
                .frame(width: Self.width, height: Self.height)
        case .sheetTemplate:
            SheetTemplate(String("Delivery options")) {
                VStack(alignment: .leading) {
                    ListRow(Text(verbatim: "Standard"), subtitle: Text(verbatim: "Arrives Thursday"))
                    ListRow(Text(verbatim: "Express"), subtitle: Text(verbatim: "Arrives tomorrow"))
                }
            } bar: {
                ActionBar(primary: BarAction(Text(verbatim: "Choose")) {})
            }
            .frame(width: Self.width, height: Self.height)
        case .categoryBrowserTemplate:
            Self.categoryBrowser
                .frame(width: Self.width, height: Self.height)
        case .cameraTemplate:
            Self.camera
                .frame(width: Self.width, height: Self.height)
        case .liveStreamTemplate:
            Self.liveStream
                .frame(width: Self.width, height: Self.height)
        case .liveProgressTemplate:
            Self.liveProgress
                .frame(width: Self.width)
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
        case .formTemplate:
            FormTemplate(
                focus: $focus,
                fields: [TemplateSampleField.name, .email],
                problems: [FormProblem(TemplateSampleField.email, name: Text(verbatim: "Email"), Self.emailProblem)],
                hasChanges: true
            ) {
                Section {
                    FormField(Text(verbatim: "Name"), text: .constant("Asha Rao"), isRequired: true)
                        .formField(TemplateSampleField.name, focus: $focus)
                    FormField(Text(verbatim: "Email"), text: .constant("asha@"), error: Self.emailProblem)
                        .formField(TemplateSampleField.email, focus: $focus)
                } header: {
                    Text(verbatim: "About you")
                }
            } bar: { form in
                ActionBar(primary: BarAction(Text(verbatim: "Save")) { form.save() })
            } save: {}
        case .searchTemplate:
            SearchTemplate(text: .constant("lamp")) {
                Section {
                    ListRow(Text(verbatim: "Desk lamp"), subtitle: Text(verbatim: "Delivered"))
                    ListRow(Text(verbatim: "Floor lamp"), subtitle: Text(verbatim: "In your wishlist"))
                } header: {
                    SectionHeader(Text(verbatim: "Orders"), count: 2)
                }
            }
        case .searchTemplateIdle:
            SearchTemplate(text: .constant("")) {
                EmptyView()
            } suggestions: {
                Section {
                    SearchSuggestionRow("desk lamp", kind: .recent, index: 0) {}
                    SearchSuggestionRow("running shoes", kind: .recent, index: 1) {}
                } header: {
                    SectionHeader(Text(verbatim: "Recent"))
                }
            }
        case .listTemplate, .listTemplateLoading, .listTemplateOffline, .listTemplateEmpty, .gridTemplate,
             .gridTemplateLoading, .detailTemplate, .stepFlowTemplate, .outcomeTemplate, .signInTemplate,
             .callTemplate, .discoveryTemplate, .conversationTemplate, .onboardingTemplate, .lockTemplate,
             .shareCodeTemplate, .mediaSendTemplate, .placePickerTemplate, .sheetTemplate, .categoryBrowserTemplate,
             .cameraTemplate, .liveStreamTemplate, .liveProgressTemplate, .gridTemplateModules,
             .gridTemplatePageFailed:
            // Drawn by the body itself, as a screen or as a utility.
            EmptyView()
        }
    }

    /// What's wrong with the form sample's email.
    private static var emailProblem: ValidationMessage {
        ValidationMessage(String("Enter an email address like name@example.com"), reason: .format)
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
            card(name)
        }
    }

}

/// The samples of the templates that take the screen for one purpose, apart from the view's body so it stays short.
extension TemplateSampleView {
    /// The samples of the templates that take the screen for one purpose.
    @ViewBuilder
    var screenSample: some View {
        switch sample {
        case .outcomeTemplate:
            OutcomeTemplate(
                String("Order placed"),
                status: .success,
                detail: Text(verbatim: "We'll tell you when it's on its way.")
            ) {
                ListRow(Text(verbatim: "Order"), trailing: { Text(verbatim: "#40213") })
                ListRow(Text(verbatim: "Total"), trailing: { Text(verbatim: "₹1,240") })
            } bar: {
                ActionBar(
                    primary: BarAction(Text(verbatim: "Done")) {},
                    secondary: BarAction(Text(verbatim: "View order")) {}
                )
            }
        case .signInTemplate:
            SignInTemplate(step: .constant(.identifier), consent: .constant(false)) { _ in
                FormField(Text(verbatim: "Email"), text: .constant("asha@example.com"))
            } code: { _ in
                CodeField(code: .constant(""))
            } brand: {
                Text(verbatim: "Welcome back")
                    .textRole(.title)
            } consentLabel: {
                Text(verbatim: "I agree to the Terms of Service")
            } footnote: {
                Footnote(String("We'll email you a code to check it's you."))
            } bar: { signIn in
                ActionBar(primary: BarAction(Text(verbatim: "Continue")) { signIn.submit() })
            } submit: { _ in }
        case .callTemplate:
            CallTemplate(phase: .connected) {
                HStack {
                    IconButton(String("Mute"), systemImage: "mic.slash.fill") {}
                    IconButton(String("Camera"), systemImage: "video.fill") {}
                    IconButton(String("End"), systemImage: "phone.down.fill", role: .destructive) {}
                }
            } header: {
                CallHeader("Asha Rao", status: Text(verbatim: "Connected"))
            } corner: {
                Avatar("You", size: .large)
            }
        case .discoveryTemplate:
            DiscoveryTemplate {
                VStack(alignment: .leading) {
                    Color.clear
                        .surface(.card)
                    Text(verbatim: "Asha, 29 · Designer in Pune")
                }
            } actions: {
                SwipeActionBar(actions: [.init(.pass), .init(.like)]) { _ in }
            } header: {
                Text(verbatim: "Nearby · Ages 25 to 35")
            }
        case .conversationTemplate:
            ConversationTemplate(items: [0, 1, 2]) { item, _ in
                Text(verbatim: ["Are we still on for tonight?", "Yes, at eight", "See you there"][item])
                    .frame(maxWidth: .infinity, alignment: item.isMultiple(of: 2) ? .leading : .trailing)
            } banners: {
                Banner(String("Not in your contacts"), systemImage: "person.fill.questionmark")
            } composer: {
                Text(verbatim: "Message")
            }
        case .listTemplate, .listTemplateLoading, .listTemplateOffline, .listTemplateEmpty, .gridTemplate,
             .gridTemplateLoading, .detailTemplate, .stepFlowTemplate, .infoTemplate, .settingsTemplate,
             .formTemplate, .searchTemplate, .searchTemplateIdle, .onboardingTemplate, .lockTemplate,
             .shareCodeTemplate, .mediaSendTemplate, .placePickerTemplate, .sheetTemplate, .categoryBrowserTemplate,
             .cameraTemplate, .liveStreamTemplate, .liveProgressTemplate, .gridTemplateModules,
             .gridTemplatePageFailed:
            // Drawn by the body itself, as a page or as a utility.
            EmptyView()
        }
    }
}

/// The samples of the templates for an app's utility screens, apart from the view's body so it stays short.
extension TemplateSampleView {
    /// The samples of the templates for an app's utility screens: its onboarding, its lock, a code to share, photos
    /// about to be sent and a place to send.
    @ViewBuilder
    var utilitySample: some View {
        switch sample {
        case .onboardingTemplate:
            OnboardingTemplate(page: .constant(0)) {
                VStack {
                    Text(verbatim: "Plan trips together")
                        .textRole(.title)
                    Text(verbatim: "Share a plan with friends and see each change as it happens.")
                        .textRole(.secondary)
                }
                .multilineTextAlignment(.center)
                Text(verbatim: "Split costs as you go")
                    .textRole(.title)
            } finalPage: { _ in
                Text(verbatim: "Turn on notifications")
                    .textRole(.title)
            } bar: { onboarding in
                ActionBar(
                    primary: BarAction(Text(verbatim: "Continue")) { onboarding.next() },
                    secondary: BarAction(Text(verbatim: "Skip")) { onboarding.skip() }
                )
            } complete: {}
        case .lockTemplate:
            LockTemplate { lock in
                NumberPad(code: .constant("12"), length: 6, rejections: lock.failedAttempts)
            } brand: {
                Text(verbatim: "Locked")
                    .textRole(.title)
            } biometrics: {
                Label(String("Unlock with Face ID"), systemImage: "faceid")
            } note: { _ in
                Text(verbatim: "5 attempts left")
                    .textRole(.secondary)
            } unlock: { _ in
                // As if people cancelled the system's prompt, so the sample counts no failed attempt.
                throw CancellationError()
            }
        case .shareCodeTemplate:
            ShareCodeTemplate(
                resetTitle: Text(verbatim: "Reset Link"),
                resetMessage: Text(verbatim: "Your old link and code stop working.")
            ) {
                QRCodeImage(String("https://example.com/add/asha"), label: Text(verbatim: "Asha's code"))
            } header: {
                Text(verbatim: "Asha Rao")
                    .textRole(.title)
            } link: {
                CopyableText(String("https://example.com/add/asha"), label: Text(verbatim: "Link"))
            } share: {
                ShareLink(item: String("https://example.com/add/asha"))
            } scan: {
                Button(String("Scan a Code"), systemImage: "qrcode.viewfinder") {}
            } reset: {}
        case .mediaSendTemplate:
            MediaSendTemplate(itemCount: 2) {
                ImagePlaceholder()
            } tools: {
                HStack {
                    IconButton(String("Crop"), systemImage: "crop") {}
                    IconButton(String("Draw"), systemImage: "pencil.tip") {}
                }
            } options: { mediaSend in
                Toggle(isOn: mediaSend.option(0, isOn: .constant(false))) {
                    Text(verbatim: "View once")
                }
            } caption: { _ in
                Text(verbatim: "Add a caption")
                    .textRole(.secondary)
            } recipients: {
                Text(verbatim: "To Asha Rao")
            } send: {}
        case .placePickerTemplate:
            PlacePickerTemplate {
                // A stand-in for the app's map, which stays in the app.
                ImagePlaceholder()
            } search: {
                SearchField(String("Search for a place"), text: .constant(""))
            } currentLocation: { picker in
                PlaceRow(String("Send your current location"), index: 0, isCurrentLocation: true) {
                    picker.choose(0, in: .current)
                }
            } places: { picker in
                PlaceRow(String("Corner Café"), address: Text(verbatim: "Market Street"), index: 0) {
                    picker.choose(0, in: .nearby)
                }
            } bar: { picker in
                ActionBar(
                    primary: BarAction(Text(verbatim: "Send This Location")) { picker.choose(0, in: .current) },
                    secondary: BarAction(Text(verbatim: "Share Live Location")) { picker.chooseLiveLength(0) }
                )
            } recentre: {}
        case .listTemplate, .listTemplateLoading, .listTemplateOffline, .listTemplateEmpty, .gridTemplate,
             .gridTemplateLoading, .detailTemplate, .stepFlowTemplate, .infoTemplate, .settingsTemplate,
             .formTemplate, .searchTemplate, .searchTemplateIdle, .outcomeTemplate, .signInTemplate, .callTemplate,
             .discoveryTemplate, .conversationTemplate, .sheetTemplate, .categoryBrowserTemplate,
             .cameraTemplate, .liveStreamTemplate, .liveProgressTemplate, .gridTemplateModules,
             .gridTemplatePageFailed:
            // Drawn by the body itself, as a page or as a screen.
            EmptyView()
        }
    }
}

/// The samples of the templates for browsing and buying, over a camera or a stream, and of a Live Activity, apart
/// from the view's body so it stays short.
extension TemplateSampleView {
    /// A grid with a banner above its cards, a row of deals across it after the second card, and its end row, as
    /// there's no more to ask for.
    var gridWithModules: some View {
        GridTemplate {
            ForEach(["Linen shirt", "Desk lamp", "Running shoes", "Water bottle"], id: \.self) { name in
                card(name)
                if name == "Desk lamp" {
                    ListRow(Text(verbatim: "Today's deals"), subtitle: Text(verbatim: "Up to 40% off"))
                        .surface(.card)
                        .gridFullWidth()
                }
            }
        } modules: {
            Banner(Text(verbatim: "Free delivery this week"), systemImage: "shippingbox", tone: .success)
        } end: {
            Text(verbatim: "That's everything")
                .textRole(.secondary)
        }
    }

    /// A card: a picture's place on the theme's card surface over its `name`.
    func card(_ name: String) -> some View {
        VStack(alignment: .leading) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .surface(.card)
            Text(verbatim: name)
        }
    }

    /// A shop's aisles in the rail, Fruit chosen, and what Fruit holds beside them, under the shop's search.
    static var categoryBrowser: some View {
        CategoryBrowserTemplate(items: DisplaySampleView.aisles, selection: .constant("Fruit")) { aisle in
            Label(aisle.id, systemImage: aisle.symbol)
        } pane: { aisle in
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(Text(verbatim: aisle.id))
                ForEach(["Apples", "Bananas", "Mangoes", "Oranges"], id: \.self) { name in
                    Text(verbatim: name)
                }
            }
        } search: {
            SearchField(String("Search for products"), text: .constant(""))
        }
    }

    /// A camera scanning, where to aim over it and a shutter under it.
    static var camera: some View {
        CameraTemplate(mode: .scan) {
            // A stand-in for the app's camera, which stays in the app.
            ImagePlaceholder()
        } overlay: {
            ViewfinderFrame()
                .frame(width: 220, height: 220)
        } controls: {
            ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
        }
    }

    /// A stream that's on now: its host and how many watch, a product pinned over its chat.
    static var liveStream: some View {
        LiveStreamTemplate(phase: .live) {
            // A stand-in for the app's player, which stays in the app.
            ImagePlaceholder()
        } header: {
            HStack {
                Avatar("Asha Rao", size: .small)
                Text(verbatim: "Asha Rao")
                Spacer()
                CountText(1_240)
            }
        } pinned: { _ in
            ListRow(Text(verbatim: "Linen shirt"), subtitle: Text(verbatim: "₹1,240"))
        } chat: {
            VStack(alignment: .leading) {
                Text(verbatim: "Is it in blue?")
                Text(verbatim: "Love the colour")
            }
        }
    }

    /// An order's progress on the lock screen: packed, arriving on a fixed day.
    static var liveProgress: some View {
        LiveProgressTemplate(
            .lockScreen,
            stages: [
                ProgressStep(id: "placed", title: Text(verbatim: "Placed"), status: .complete),
                ProgressStep(id: "packed", title: Text(verbatim: "Packed"), status: .current),
                ProgressStep(id: "sent", title: Text(verbatim: "Sent"), status: .upcoming),
                ProgressStep(id: "arrived", title: Text(verbatim: "Arrived"), status: .upcoming)
            ],
            arrival: nil
        ) {
            Text(verbatim: "Your order")
        } brand: {
            Icon(systemImage: "shippingbox.fill")
        }
    }
}
