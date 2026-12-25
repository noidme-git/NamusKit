import SwiftUI

/// How a kit sheet closed: what its owner writes as it goes.
enum SheetCloseSource: Hashable, Sendable, CaseIterable {
    /// Its close button: Close, or the words its owner gives it, such as a footnote's Done.
    case closeButton
    /// VoiceOver's escape, its two-finger scrub.
    case escape
    /// Anything else: swiped down, or closed by the app.
    case elsewhere
}

/// The frame of a sheet the kit draws: the one owner of how ``SheetTemplate``'s and ``Footnote``'s sheets look, stand
/// and close. ``FilterSheet`` and the kit's report sheet, which keep their titles and buttons in a navigation bar,
/// still draw their own sheets on the ``SurfaceRole/sheet`` surface.
///
/// A header holds the title, a heading at the leading edge, which VoiceOver reads first, and the close button at the
/// trailing edge, stacked under the title at accessibility text sizes; or the close button alone. Under it the
/// content scrolls when it's taller than the sheet, and the owner's bar stays at the bottom; at accessibility text
/// sizes the header scrolls with the content, so a long title never takes the whole sheet. The sheet offers the
/// owner's detents, the large one alone at accessibility text sizes, a fitted one as tall as all of it once it's
/// measured; it stands on the theme's ``SurfaceRole/sheet`` surface, the theme's spacing round its parts, and keeps
/// the system's corners. Its close button and VoiceOver's escape both close it.
///
/// It writes nothing to the log: its owner writes, under its own category, through `onShown` as it shows, with the
/// detent it opens at, and `onClosed` as it goes, with how it closed.
///
/// - Made of: the title in the headline role, a ``TextButtonStyle`` close button, a `ScrollView` of the content, the
///   owner's bar, the system's detents, and the sheet surface.
/// - Used by: ``SheetTemplate`` and ``Footnote``'s explanation.
struct SheetChrome<Content: View, Bar: View>: View {
    private let title: Text?
    private let closeWords: LocalizedStringResource
    private let detents: [SheetDetent]
    private let onShown: (SheetDetent) -> Void
    private let onClosed: (SheetCloseSource) -> Void
    private let content: Content
    private let bar: Bar

    /// A sheet titled `title`, or untitled, closed by a button that says `closeWords`, offering `detents`, which tells
    /// its owner through `onShown` as it shows and `onClosed` as it goes.
    init(
        title: Text?,
        closeWords: LocalizedStringResource = KitWords.close,
        detents: [SheetDetent],
        onShown: @escaping (SheetDetent) -> Void,
        onClosed: @escaping (SheetCloseSource) -> Void,
        @ViewBuilder content: () -> Content,
        @ViewBuilder bar: () -> Bar = { EmptyView() }
    ) {
        self.title = title
        self.closeWords = closeWords
        self.detents = detents
        self.onShown = onShown
        self.onClosed = onClosed
        self.content = content()
        self.bar = bar()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var closing: SheetCloseSource?
    @State private var chosen: Int?
    @State private var heights = SheetHeights()

    var body: some View {
        let offered = SheetChromeLook.presentationDetents(
            detents,
            fittedHeight: heights.fitted,
            stacksContent: theme.stacksContent
        )
        // At accessibility text sizes the header scrolls with the content, so large words never take the sheet.
        let scrollsHeader = theme.stacksContent
        let parts = VStack(alignment: .leading, spacing: theme.spacing.small) {
            if !scrollsHeader {
                header
            }
            ScrollView {
                VStack(alignment: .leading, spacing: theme.spacing.small) {
                    if scrollsHeader {
                        header
                    }
                    content
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            measure { $0.content = height }
                        }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                measure { $0.scroll = height }
            }
        }
        .padding(theme.spacing.large)
        overBar(parts)
            .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { height in
                measure { $0.sheet = height }
            }
            .viewAccessibility(SheetChromeLook.accessibility) { (source: SheetCloseSource) in
                close(by: source)
            }
            .presentationDetents(
                Set(offered),
                selection: Binding(
                    get: { SheetChromeLook.chosen(chosen, in: offered) },
                    set: { chosen = offered.firstIndex(of: $0) }
                )
            )
            .sheetSurface()
            .onAppear {
                onShown(SheetChromeLook.openingDetent(detents, stacksContent: theme.stacksContent))
            }
            .onDisappear {
                onClosed(closing ?? .elsewhere)
            }
    }

    /// `parts` over the owner's bar, where it gave one. A sheet with none keeps no room at its foot: an empty inset
    /// there, under the sheet's padding, left its scrolling content drawing nothing where the sheet has no safe area
    /// at its foot.
    @ViewBuilder private func overBar(_ parts: some View) -> some View {
        if Bar.self == EmptyView.self {
            parts
        } else {
            parts.safeAreaInset(edge: .bottom, spacing: 0) {
                bar
            }
        }
    }

    /// The title and the close button beside it, or the close button alone at the trailing edge.
    @ViewBuilder private var header: some View {
        if let title {
            let layout = theme.sideBySideLayout(
                alignment: .firstTextBaseline,
                spacing: theme.spacing.medium,
                stackedSpacing: theme.spacing.xSmall
            )
            layout {
                title
                    .textRole(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .viewAccessibility(SheetChromeLook.titleAccessibility)
                closeButton
            }
            .textMarkRoom()
        } else {
            closeButton
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// The button that closes the sheet, in the owner's words.
    private var closeButton: some View {
        Button {
            close(by: .closeButton)
        } label: {
            Text(closeWords)
        }
        .buttonStyle(TextButtonStyle())
        .viewAccessibility(SheetChromeLook.closeAccessibility) { (source: SheetCloseSource) in
            close(by: source)
        }
    }

    /// Closes the sheet, noting how, so its owner writes it as the sheet goes.
    private func close(by source: SheetCloseSource) {
        closing = source
        dismiss()
    }

    /// Changes what the sheet measured of itself, where it offers a fitted detent, which is what needs it.
    private func measure(_ change: (inout SheetHeights) -> Void) {
        guard detents.contains(.fitted) else { return }
        change(&heights)
    }
}

/// What a sheet measured of itself for a fitted detent: its height, the room its scrolling content is given, and the
/// content's own height, in points; 0 until measured.
struct SheetHeights: Equatable {
    var sheet: CGFloat = 0
    var scroll: CGFloat = 0
    var content: CGFloat = 0

    /// The height a fitted detent stands at; nil until the sheet has measured itself.
    var fitted: CGFloat? {
        SheetChromeLook.fittedHeight(sheet: sheet, scroll: scroll, content: content)
    }
}

/// A kit sheet's rules: what VoiceOver hears of it, its title and its close button, the detents it offers and opens
/// at, and how tall a fitted one is.
enum SheetChromeLook {
    /// What VoiceOver hears of the sheet: a container, which its escape closes.
    static let accessibility = ViewAccessibility(
        element: .container,
        escape: ViewAccessibility.ActionValue(SheetCloseSource.escape)
    )

    /// What VoiceOver hears of the title: its words, as a heading.
    static let titleAccessibility = ViewAccessibility(traits: .isHeader)

    /// What VoiceOver hears of the close button: its words, as a button, its activation closing the sheet through the
    /// seam that notes how.
    static let closeAccessibility = ViewAccessibility(
        activation: ViewAccessibility.ActionValue(SheetCloseSource.closeButton)
    )

    /// The detents the sheet offers for the owner's `detents`, in their order: at accessibility text sizes, where the
    /// theme `stacksContent`, or with none, the large one alone; a fitted one at `fittedHeight`, or the medium one
    /// until the sheet has measured itself.
    static func presentationDetents(
        _ detents: [SheetDetent],
        fittedHeight: CGFloat?,
        stacksContent: Bool
    ) -> [PresentationDetent] {
        guard !stacksContent, !detents.isEmpty else { return [.large] }
        return detents.map { detent in
            switch detent {
            case .medium: .medium
            case .large: .large
            case .fitted: fittedHeight.map { .height($0) } ?? .medium
            }
        }
    }

    /// The detent the sheet opens at: the owner's first, or the large one at accessibility text sizes or with none.
    static func openingDetent(_ detents: [SheetDetent], stacksContent: Bool) -> SheetDetent {
        guard !stacksContent, let first = detents.first else { return .large }
        return first
    }

    /// The detent at `place` among those `offered`, the first where people haven't chosen one, and the last where
    /// fewer are offered now, as at accessibility text sizes: chosen by its place, so a fitted one stays chosen as the
    /// sheet measures it.
    static func chosen(_ place: Int?, in offered: [PresentationDetent]) -> PresentationDetent {
        guard !offered.isEmpty else { return .large }
        return offered[min(max(place ?? 0, 0), offered.count - 1)]
    }

    /// How tall a fitted sheet stands: the sheet's `sheet` height, less the `scroll` room its content is given, plus
    /// the `content`'s own height, rounded up to a whole point; nil until both the sheet and its content are measured.
    static func fittedHeight(sheet: CGFloat, scroll: CGFloat, content: CGFloat) -> CGFloat? {
        guard sheet > 0, content > 0 else { return nil }
        return (sheet - scroll + content).rounded(.up)
    }
}
