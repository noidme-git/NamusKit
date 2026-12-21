import NamusKitCore
import SwiftUI

/// Every public component of the kit, in the states worth seeing: what the previews show in each built-in theme, and
/// what the tests render in each. Each group of components lists its own samples, so every switch over a group names
/// each of its samples, and none can be added without being drawn and accounted for.
enum ComponentSample: Hashable, CaseIterable, Identifiable {
    /// A sample of the kit's base components: avatars, badges, chips, buttons, rows, banners, fields, surfaces, type,
    /// motion and haptics.
    case base(BaseSample)
    /// A sample of text, prices and counts.
    case text(TextSample)
    /// A sample of a mark, a placeholder or the card surface button.
    case mark(MarkSample)
    /// A sample of a control, a layout or an overlay: the scrim, concealed content, the flow, the slider's parts
    /// and its filled track, swatches, the symbol toggle, the gauges, a code's boxes, the rings and the checkbox
    /// toggle.
    case control(ControlSample)
    /// A sample of the shapes, marks and text a conversation shows.
    case conversation(ConversationSample)
    /// A sample of a gesture modifier: a swipe, a selectable row, a view that snaps to corners, a hold.
    case gesture(GestureSample)
    /// A sample of a component that shows where something is: pages, a deadline, steps, a history.
    case progress(ProgressSample)
    /// A sample of a component that shows or takes content: a rating, tags, a section header, long words, a fact.
    case content(ContentSample)
    /// A sample of a component people choose or adjust with: a quantity stepper, a range slider, a chip group, a filter
    /// token, a sort menu.
    case input(InputSample)
    /// A sample of a component that shows something: a price label, a rating, a loaded image, a failed empty state, an
    /// action bar.
    case display(DisplaySample)
    /// A sample of a component people fill in forms with: a phone number field, a form field, a cooldown button.
    case form(FormSample)
    /// A sample of a component every kind of app shows: a footnote, a feature row, gated content, a sponsored mark, a
    /// banner's bar, links that ask before they open.
    case common(CommonSample)
    /// A sample of a component people type or copy into: a search field, a suggestion row, a code field, copyable text.
    case entry(EntrySample)
    /// A sample of a component that answers what people do: a toast, a swipe action bar, a histogram row.
    case feedback(FeedbackSample)
    /// A sample of a component about a person: an avatar's presence dot, edit button and ring, an address card.
    case people(PeopleSample)
    /// A sample of a component a conversation is made of: a time line, a notice, typing, reactions, a voice message, a
    /// transfer, the send button, the jump button.
    case chat(ChatSample)
    /// A sample of a component a call or a contact's page is made of: an action tile, a call's header, a call row, a
    /// call's controls, a call's grid of people.
    case call(CallSample)
    /// A sample of a component that measures or sets out values: a scale, a threshold, how complete something is, a
    /// table.
    case measure(MeasureSample)
    /// A sample of what people share or check with each other: a place, a shared contact, a security code.
    case share(ShareSample)
    /// A sample of a component a camera screen is made of: the shutter.
    case media(MediaSample)
    /// A sample of a component an app's settings are made of: the theme picker.
    case setting(SettingSample)
    /// A sample of a component about people's profiles and the requests between them: a request's action bar and
    /// its row, a profile's tile, photo gallery and sections, and the safety menu.
    case profile(ProfileSample)
    /// A sample of a component about buying and orders: the offers on an order.
    case shop(ShopSample)
    /// A sample of a template: a screen's layout, with its slots filled.
    case template(TemplateSample)
    /// A page: a template wired to sample data and state, in the state the gallery shows.
    case page(PageSample)

    static var allCases: [ComponentSample] {
        BaseSample.allCases.map(Self.base) + TextSample.allCases.map(Self.text) + MarkSample.allCases.map(Self.mark)
            + ControlSample.allCases.map(Self.control) + ConversationSample.allCases.map(Self.conversation)
            + GestureSample.allCases.map(Self.gesture) + ProgressSample.allCases.map(Self.progress)
            + ContentSample.allCases.map(Self.content)
            + InputSample.allCases.map(Self.input)
            + DisplaySample.allCases.map(Self.display)
            + FormSample.allCases.map(Self.form)
            + CommonSample.allCases.map(Self.common)
            + EntrySample.allCases.map(Self.entry) + FeedbackSample.allCases.map(Self.feedback)
            + PeopleSample.allCases.map(Self.people)
            + ChatSample.allCases.map(Self.chat)
            + CallSample.allCases.map(Self.call)
            + MeasureSample.allCases.map(Self.measure)
            + ShareSample.allCases.map(Self.share)
            + MediaSample.allCases.map(Self.media)
            + SettingSample.allCases.map(Self.setting)
            + ProfileSample.allCases.map(Self.profile)
            + ShopSample.allCases.map(Self.shop)
            + TemplateSample.allCases.map(Self.template)
            + PageSample.allCases.map(Self.page)
    }

    var id: Self {
        self
    }

    /// The sample's name, shown above it in the gallery.
    var name: String {
        switch self {
        case .base(let sample): sample.rawValue
        case .text(let sample): sample.rawValue
        case .mark(let sample): sample.rawValue
        case .control(let sample): sample.rawValue
        case .conversation(let sample): sample.rawValue
        case .gesture(let sample): sample.rawValue
        case .progress(let sample): sample.rawValue
        case .content(let sample): sample.rawValue
        case .input(let sample): sample.rawValue
        case .display(let sample): sample.rawValue
        case .form(let sample): sample.rawValue
        case .common(let sample): sample.rawValue
        case .entry(let sample): sample.rawValue
        case .feedback(let sample): sample.rawValue
        case .people(let sample): sample.rawValue
        case .chat(let sample): sample.rawValue
        case .call(let sample): sample.rawValue
        case .measure(let sample): sample.rawValue
        case .share(let sample): sample.rawValue
        case .media(let sample): sample.rawValue
        case .setting(let sample): sample.rawValue
        case .profile(let sample): sample.rawValue
        case .shop(let sample): sample.rawValue
        case .template(let sample): sample.rawValue
        case .page(let sample): sample.rawValue
        }
    }
}

/// One sample, drawn with the theme above it.
struct ComponentSampleView: View {
    let sample: ComponentSample

    var body: some View {
        switch sample {
        case .base(let sample): BaseSampleView(sample: sample)
        case .text(let sample): TextSampleView(sample: sample)
        case .mark(let sample): MarkSampleView(sample: sample)
        case .control(let sample): ControlSampleView(sample: sample)
        case .conversation(let sample): ConversationSampleView(sample: sample)
        case .gesture(let sample): GestureSampleView(sample: sample)
        case .progress(let sample): ProgressSampleView(sample: sample)
        case .content(let sample): ContentSampleView(sample: sample)
        case .input(let sample): InputSampleView(sample: sample)
        case .display(let sample): DisplaySampleView(sample: sample)
        case .form(let sample): FormSampleView(sample: sample)
        case .common(let sample): CommonSampleView(sample: sample)
        case .entry(let sample): EntrySampleView(sample: sample)
        case .feedback(let sample): FeedbackSampleView(sample: sample)
        case .people(let sample): PeopleSampleView(sample: sample)
        case .chat(let sample): ChatSampleView(sample: sample)
        case .call(let sample): CallSampleView(sample: sample)
        case .measure(let sample): MeasureSampleView(sample: sample)
        case .share(let sample): ShareSampleView(sample: sample)
        case .media(let sample): MediaSampleView(sample: sample)
        case .setting(let sample): SettingSampleView(sample: sample)
        case .profile(let sample): ProfileSampleView(sample: sample)
        case .shop(let sample): ShopSampleView(sample: sample)
        case .template(let sample): TemplateSampleView(sample: sample)
        case .page(let sample): PageSampleView(sample: sample)
        }
    }
}

/// Every sample in one column, on the surface the theme gives a screen's background.
struct ComponentGallery: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing.large) {
                ForEach(ComponentSample.allCases) { sample in
                    VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                        Text(verbatim: sample.name)
                            .textRole(.caption)
                        ComponentSampleView(sample: sample)
                    }
                }
            }
            .padding(theme.spacing.large)
        }
        .surface(.background)
        .logsShowing(GallerySummary(sampleCount: ComponentSample.allCases.count), as: GalleryEvents.self)
    }
}

/// What the log may say about the gallery: how many samples it shows.
struct GallerySummary: Equatable {
    /// The number of samples.
    let sampleCount: Int
}

/// What the gallery writes to the log, under "ui.gallery": when it shows, changes and goes.
struct GalleryEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.gallery"

    /// Events written to `log`, under the gallery's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The gallery appeared, showing `summary`'s samples.
    func appeared(_ summary: GallerySummary) {
        log.notice("appeared samples=\(summary.sampleCount)")
    }

    /// The samples the gallery shows changed.
    func changed(_ summary: GallerySummary) {
        log.notice("changed samples=\(summary.sampleCount)")
    }

    /// The gallery went.
    func disappeared() {
        log.notice("disappeared")
    }
}

/// The gallery in a built-in family picked from every one there is, light and dark side by side, writing every level
/// of the kit's entries to the system log, where Xcode's console shows them. The picker lists
/// `Theme.Family.allCases`, so a family added there has its gallery here.
private struct FamilyGalleryPreview: View {
    @State private var family = Theme.Family.glass
    @State private var log = Log(
        category: "ui",
        sink: SystemLogSink(subsystem: "NamusKitUI", privacy: .public),
        minimumLevel: .debug
    )

    var body: some View {
        VStack(spacing: 0) {
            Picker(String("Theme"), selection: $family) {
                ForEach(Theme.Family.allCases, id: \.self) { family in
                    Text(verbatim: family.previewName).tag(family)
                }
            }
            .pickerStyle(.segmented)
            .padding()
            HStack(spacing: 0) {
                ComponentGallery()
                    .environment(\.colorScheme, .light)
                ComponentGallery()
                    .environment(\.colorScheme, .dark)
            }
            .theme(family.theme)
        }
        .log(log)
    }
}

#Preview("Gallery in each family") {
    FamilyGalleryPreview()
}
