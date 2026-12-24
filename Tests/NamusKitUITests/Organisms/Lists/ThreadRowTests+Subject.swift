import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A conversation about a subject, such as a listing or a booking: its photo with the person's avatar on its corner,
/// and its title and price on a line under the name, read after the name and before the time.
extension ThreadRowTests {
    static let bike = ImageReference(id: "bike-photo")
    static let bikePrice = Pricing(amount: 12_500, currencyCode: "INR")

    /// A conversation about a road bike, with its photo and price.
    static let aboutBike = ThreadSummary(
        id: "t4",
        title: "Asha Rao",
        verifications: [.phone],
        subject: .init(Text(verbatim: "Road bike, 21 gears"), image: bike, price: bikePrice),
        lastItem: .init(excerpt: Text(verbatim: "Is it still available?"), date: date),
        unreadCount: 1,
        presence: .online
    )

    static func about(_ subject: ThreadSummary.Subject?, presence: Presence = .online) -> ThreadSummary {
        var thread = aboutBike
        thread.subject = subject
        thread.presence = presence
        return thread
    }

    @Test(
        "The photo takes a whole-point side and the avatar a diameter on the 2-point grid; they overlap at the corner",
        arguments: [40.0, 56, 84], [1.0, 2]
    )
    func geometry(side: CGFloat, cutOut: CGFloat) {
        let picture = ThreadRowLook.SubjectPicture(side: side, cutOut: cutOut)
        #expect(picture.side == side)
        #expect(picture.photoSide == picture.photoSide.rounded(), "a picture's side is a whole point")
        #expect(picture.avatarRoom.truncatingRemainder(dividingBy: 2) == 0, "a diameter is on the 2-point grid")
        #expect(picture.photoSide < side && picture.avatarRoom < side)
        #expect(picture.photoSide + picture.avatarRoom > side, "they overlap")
        #expect(picture.avatarDiameter == picture.avatarRoom - 2 * cutOut)
        #expect(picture.avatarDiameter > 0)
    }

    @Test("The worked sizes: 40, 56 and 84 points across, with a 2-point ring")
    func geometryExamples() {
        let sizes = [40.0, 56, 84].map { ThreadRowLook.SubjectPicture(side: $0, cutOut: 2) }
        #expect(sizes.map(\.photoSide) == [32, 45, 67])
        #expect(sizes.map(\.avatarRoom) == [20, 28, 42])
        #expect(sizes.map(\.avatarDiameter) == [16, 24, 38])
    }

    @Test("A subject's photo is the picture, with the avatar on its corner; without a photo the avatar is, as before")
    func picture() {
        let withPhoto = AppliedAccessibilityReading.values(in: Self.row(Self.aboutBike))
        #expect(withPhoto.contains(ThreadRowLook.subjectPictureAccessibility))
        #expect(!withPhoto.contains(ThreadRowLook.leadingAccessibility))
        let noPhoto = Self.about(.init(Text(verbatim: "Road bike")))
        let withoutPhoto = AppliedAccessibilityReading.values(in: Self.row(noPhoto))
        #expect(withoutPhoto.contains(ThreadRowLook.leadingAccessibility))
        #expect(!withoutPhoto.contains(ThreadRowLook.subjectPictureAccessibility))
        let none = AppliedAccessibilityReading.values(in: Self.row(Self.about(nil)))
        #expect(none.contains(ThreadRowLook.leadingAccessibility))
        #expect(!none.contains(ThreadRowLook.subjectPictureAccessibility))
    }

    @Test("The avatar on the photo's corner keeps its presence dot, drawn and read")
    func cornerPresence() throws {
        let online = DecoratedAvatarLook.accessibility(presence: .online, ring: nil)
        let applied = AppliedAccessibilityReading.values(in: Self.row(Self.aboutBike))
        #expect(applied.contains(online), "Online is read")
        #expect(AccessibilityWords(online).value == "Online")
        func drawn(_ presence: Presence) throws -> Int {
            let row = ThreadRow(Self.about(Self.aboutBike.subject, presence: presence)) {}.frame(width: 360)
            return try ComponentDirection.draw(row, in: .solid, direction: .leftToRight).ink
        }
        #expect(try drawn(.online) != drawn(.hidden), "the dot is drawn")
    }

    /// The Mac's text doesn't grow with Dynamic Type, so the sizes are read where the picture takes them: the row's
    /// avatar at a text scale, the corner avatar it draws in that square, and the dot that avatar picks.
    @Test(
        "The corner avatar's dot is the small one, 6 points, and the regular one, 8, at the largest text sizes",
        arguments: Theme.Family.allCases
    )
    func cornerDotSize(family: Theme.Family) {
        let theme = ResolvedTheme(theme: family.theme, settings: .standard)
        let avatar = ThreadRowMetrics(theme.components.threadRow, in: theme).avatarSize
        func dot(textScale: CGFloat) -> IndicatorDot.Size {
            let picture = ThreadRowLook.SubjectPicture(
                side: avatar.diameter(density: theme.density, textScale: textScale),
                cutOut: CutOutLook.width(theme.borders, displayScale: 3)
            )
            return AvatarPresenceLook.dotSize(for: picture.avatarSize)
        }
        #expect(dot(textScale: 1) == .small)
        #expect(IndicatorDot.Size.small.diameter == 6)
        #expect(dot(textScale: 3) == .regular, "past the avatar's growth, at the largest sizes")
        #expect(IndicatorDot.Size.regular.diameter == 8)
    }

    @Test("Under a subject the preview takes one line, two otherwise, and as many as it needs at the largest sizes")
    func previewLines() {
        #expect(ThreadRowLook.previewLineLimit(hasSubject: true, stacksContent: false) == 1)
        #expect(ThreadRowLook.previewLineLimit(hasSubject: false, stacksContent: false) == 2)
        #expect(ThreadRowLook.previewLineLimit(hasSubject: true, stacksContent: true) == nil)
        #expect(ThreadRowLook.previewLineLimit(hasSubject: false, stacksContent: true) == nil)
    }

    @Test("The name, its marks and the subject are read after the unread count and before the time")
    func titleFirst() throws {
        let unread = try #require(ThreadRowLook.unreadAccessibility(Self.aboutBike))
        #expect(ThreadRowLook.titleAccessibility.sortPriority > 0)
        #expect(ThreadRowLook.titleAccessibility.sortPriority < unread.sortPriority)
        #expect(ThreadRowLook.subjectAccessibility.sortPriority == ThreadRowLook.titleAccessibility.sortPriority)
        #expect(ThreadRowLook.subjectAccessibility.element == .combined, "its title, then its price, as one part")
        let applied = AppliedAccessibilityReading.values(in: Self.row(Self.aboutBike))
        #expect(applied.contains(ThreadRowLook.titleAccessibility))
        #expect(applied.contains(ThreadRowLook.subjectAccessibility))
    }

    @Test("The subject's price is read after its title: one price, a range and a price per period", arguments: [
        Pricing(amount: 12_500, currencyCode: "INR"),
        Pricing(price: Price(amount: 500, currencyCode: "INR"), highestPrice: Price(amount: 800, currencyCode: "INR")),
        Pricing(amount: 15_000, currencyCode: "INR", period: .month)
    ])
    func price(pricing: Pricing?) throws {
        let pricing = try #require(pricing)
        let thread = Self.about(.init(Text(verbatim: "Road bike"), image: Self.bike, price: pricing))
        let applied = AppliedAccessibilityReading.values(in: Self.row(thread))
        #expect(applied.contains(PriceFormat.pricingAccessibility(pricing)))
        let none = AppliedAccessibilityReading.values(in: Self.row(Self.about(.init(Text(verbatim: "Road bike")))))
        #expect(!none.contains(PriceFormat.pricingAccessibility(pricing)), "no price, none read")
    }

    @Test("A long subject title is cut short before its price: a longer price leaves the title less room")
    func priceStaysWhole() throws {
        func titleColumns(_ amount: Decimal) throws -> Int {
            let title = ComponentDirection.probe(ComponentDirection.red, squares: 60)
            let thread = Self.about(.init(title, price: Pricing(amount: amount, currencyCode: "INR")))
            let row = ThreadRow(thread) {}.frame(width: 360)
            let pixels = try ComponentDirection.draw(row, in: .solid, direction: .leftToRight)
            return (0..<pixels.width).count { column in
                (0..<pixels.height).contains { pixels.shows(ComponentDirection.red, column: column, row: $0) }
            }
        }
        let short = try titleColumns(5)
        let long = try titleColumns(50_00_000)
        #expect(short > 0)
        #expect(long < short, "the price keeps its whole width")
    }

    /// A price that can't fit on the line wraps, beside the title or under it at the largest sizes, rather than drawing
    /// past the row. The row is drawn a narrow phone wide, and no wider than the price takes on one line: on iOS a
    /// range per month at the largest size is already wider than a phone, and on the Mac, where text doesn't grow, the
    /// row is narrowed to it.
    @Test(
        "A range per month too wide for the row wraps inside it, at the default and the largest text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func longPriceWraps(textSize: DynamicTypeSize) throws {
        let range = try #require(Pricing(
            price: Price(amount: 1_50_000, currencyCode: "INR"),
            highestPrice: Price(amount: 2_50_000, currencyCode: "INR"),
            period: .month
        ))
        let oneLine = try ScriptDrawing.draw(PriceText(range), textSize: textSize)
        let width = min(ComponentScripts.narrowWidth, CGFloat(oneLine.frame.width / ScriptDrawing.scale))
        try ComponentScripts.expectInside(
            ThreadRow(Self.about(.init(Text(verbatim: "Road bike"), price: range))) {},
            textSize: textSize,
            width: width
        )
    }

    @Test(
        "A row about a subject draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func subjectDraws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ThreadRow(Self.aboutBike) {},
            width: 360,
            height: 96,
            family: family,
            direction: direction
        )
    }

    @Test(
        "The subject's title starts after the picture, at the leading edge, its price after it, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func subjectLeading(family: Theme.Family, direction: LayoutDirection) throws {
        let title = ComponentDirection.probe(ComponentDirection.red)
        let thread = Self.about(.init(title, image: Self.bike, price: Self.bikePrice))
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: ThreadRow(thread) {}.frame(width: 360),
            family: family,
            direction: direction
        )
    }

    /// The subject keeps to one line at the standard sizes, its title cut short first, as the name's is; at the
    /// largest sizes the title wraps and shows whole.
    @Test(
        "A subject's title in each script draws inside a narrow row, on one line, and whole at the largest size",
        arguments: ScriptSample.all
    )
    func subjectScripts(sample: ScriptSample) throws {
        func row(_ title: Text) -> some View {
            ThreadRow(
                ThreadSummary(
                    id: "one",
                    title: sample.name,
                    subject: .init(title),
                    lastItem: .init(excerpt: Text(verbatim: sample.label), date: Self.date)
                )
            ) {}
        }
        try ComponentScripts.expectInside(
            row(Text(verbatim: sample.title)),
            textSize: .large,
            width: ComponentScripts.narrowWidth
        )
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: .accessibility5, make: row)
    }

    @Test("Drawing a row about a subject writes nothing of its own")
    func subjectSilent() {
        let log = ComponentLog()
        _ = Stage(Self.row(Self.aboutBike).log(log.log))
        #expect(log.sink.entries.filter { $0.category == ThreadRowEvents.category }.isEmpty)
    }
}
