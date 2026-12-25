import NamusKitCore
import SwiftUI

/// A sheet over the screen: a title, the app's content, which scrolls inside it, and a bar at the bottom, such as
/// delivery options, a product's sizes or what a scan found.
///
/// The app presents it with SwiftUI's `sheet` and fills its slots; the template draws the sheet. The title leads its
/// header, a heading, with the kit's "Close" at the trailing edge, which closes the sheet, as VoiceOver's escape and
/// a swipe down do. The content scrolls when it's taller than the sheet; the bar, usually an ``ActionBar``, stays at
/// the bottom and draws its own surface. The sheet stands at the detents the app chooses, opening at the first, and
/// people drag it between them; at accessibility text sizes it stands at the large one alone, so large words have the
/// room, and its header scrolls with the content. It's drawn on the theme's ``SurfaceRole/sheet`` surface, with the
/// theme's spacing round its parts.
///
/// ```swift
/// .sheet(isPresented: $isChoosingDelivery) {
///     SheetTemplate("Delivery options", detents: [.fitted, .large]) {
///         ForEach(options) { option in ListRow(Text(option.title), subtitle: Text(option.arrival)) }
///     } bar: {
///         ActionBar(primary: BarAction("Choose") { choose() })
///     }
/// }
/// ```
///
/// VoiceOver reads the title first, as a heading, then Close, the content and the bar; in right-to-left languages the
/// title starts at the right and Close sits at the left. The template writes to the log under "ui.sheet-template": at
/// notice as it shows, with the detent it opens at, and at info as it goes, with how it closed: its Close, VoiceOver's
/// escape, or elsewhere, as a swipe down or the app closing it. It never writes the title or the content's words.
///
/// Don't use it for a choice that blocks everything until it's made, which is an alert's, or for a screen people
/// move through, which a `NavigationStack` pushes.
///
/// - Made of: the kit's sheet chrome: the title in the headline role, a ``TextButtonStyle`` Close, a `ScrollView` of
///   the content, the app's bar, the system's detents and the sheet surface.
/// - Used by: the sheet slots of ``CameraTemplate`` and ``PagedFeedTemplate``, and an app's sheets of choices, details
///   and results, over a screen.
public struct SheetTemplate<Content: View, Bar: View>: View {
    private let title: Text
    private let detents: [SheetDetent]
    private let content: Content
    private let bar: Bar

    /// Creates a sheet titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the sheet is for, such as "Delivery options": its heading.
    ///   - detents: The heights the sheet stands at, in order, opening at the first; the medium and the large ones by
    ///     default. With none, the large one.
    ///   - content: What the sheet shows, which scrolls inside it.
    ///   - bar: A bar at the bottom, which draws its own surface, as an ``ActionBar`` does. None by default.
    public init(
        _ titleKey: LocalizedStringKey,
        detents: [SheetDetent] = [.medium, .large],
        @ViewBuilder content: () -> Content,
        @ViewBuilder bar: () -> Bar = { EmptyView() }
    ) {
        self.init(Text(titleKey), detents: detents, content: content, bar: bar)
    }

    /// Creates a sheet titled by a localized string resource, such as one from a package's own bundle.
    ///
    /// - Parameters:
    ///   - titleResource: What the sheet is for: its heading.
    ///   - detents: The heights the sheet stands at, in order, opening at the first; the medium and the large ones by
    ///     default. With none, the large one.
    ///   - content: What the sheet shows, which scrolls inside it.
    ///   - bar: A bar at the bottom, which draws its own surface, as an ``ActionBar`` does. None by default.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        detents: [SheetDetent] = [.medium, .large],
        @ViewBuilder content: () -> Content,
        @ViewBuilder bar: () -> Bar = { EmptyView() }
    ) {
        self.init(Text(titleResource), detents: detents, content: content, bar: bar)
    }

    /// Creates a sheet titled by a string shown as it is.
    ///
    /// - Parameters:
    ///   - title: What the sheet is for: its heading.
    ///   - detents: The heights the sheet stands at, in order, opening at the first; the medium and the large ones by
    ///     default. With none, the large one.
    ///   - content: What the sheet shows, which scrolls inside it.
    ///   - bar: A bar at the bottom, which draws its own surface, as an ``ActionBar`` does. None by default.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        detents: [SheetDetent] = [.medium, .large],
        @ViewBuilder content: () -> Content,
        @ViewBuilder bar: () -> Bar = { EmptyView() }
    ) {
        self.init(Text(title), detents: detents, content: content, bar: bar)
    }

    /// Creates a sheet titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the sheet is for: its heading.
    ///   - detents: The heights the sheet stands at, in order, opening at the first; the medium and the large ones by
    ///     default. With none, the large one.
    ///   - content: What the sheet shows, which scrolls inside it.
    ///   - bar: A bar at the bottom, which draws its own surface, as an ``ActionBar`` does. None by default.
    public init(
        _ title: Text,
        detents: [SheetDetent] = [.medium, .large],
        @ViewBuilder content: () -> Content,
        @ViewBuilder bar: () -> Bar = { EmptyView() }
    ) {
        self.title = title
        self.detents = detents
        self.content = content()
        self.bar = bar()
    }

    @EnvironmentLog private var log

    /// The sheet.
    public var body: some View {
        SheetChrome(
            title: title,
            detents: detents,
            onShown: { SheetTemplateEvents(log: log).presented($0) },
            onClosed: { SheetTemplateEvents(log: log).closed($0) },
            content: { content },
            bar: { bar }
        )
    }
}

/// What a sheet template writes to the log, under "ui.sheet-template": the detent it opens at as it shows, and how it
/// closed as it goes.
struct SheetTemplateEvents {
    /// The category its entries carry.
    static let category = "ui.sheet-template"

    private let log: Log

    /// Events written to `log`, under the sheet template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The sheet showed, standing at `detent`.
    func presented(_ detent: SheetDetent) {
        log.notice("presented detent=\(name: detent)")
    }

    /// The sheet went, closed by `source`.
    func closed(_ source: SheetCloseSource) {
        log.info("closed source=\(name: source)")
    }
}

#Preview("Sheet template") {
    ThemesPreview {
        SheetTemplate(String("Delivery options")) {
            VStack(alignment: .leading) {
                ListRow(Text(verbatim: "Standard"), subtitle: Text(verbatim: "Arrives Thursday"))
                ListRow(Text(verbatim: "Express"), subtitle: Text(verbatim: "Arrives tomorrow"))
            }
        } bar: {
            ActionBar(primary: BarAction(Text(verbatim: "Choose")) {})
        }
        .frame(width: 358, height: 420)
    }
}
