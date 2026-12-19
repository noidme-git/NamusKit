import NamusKitCore
import SwiftUI

/// The pages an app shows people before they start: what it does, the few things worth knowing, and, last, the one
/// thing it asks of them, such as a permission or a first step.
///
/// The app passes its page, as an index from 0 it keeps, and its pages, each top-level view one page; the template lays
/// each page out in the middle of the screen at the readable width, scrolling where it's taller than the screen, as at
/// accessibility text sizes, and pages between them as the system pages: a swipe moves one page, and nothing moves on
/// by itself. Under the pages it draws a ``PageIndicator`` for every page, and under that the app's bar. Each other
/// part is a slot the app fills or leaves out:
///
/// - `finalPage`: the page people end on, after the app's pages, such as its permission prompt or call to action. It's
///   given an ``OnboardingProxy``, and is one page however many views make it up. Without one, or where it's an `if`
///   that's false, as once the permission is decided, the last of the app's pages is the last page.
/// - `bar`: what people do on each page, pinned at the bottom: usually an ``ActionBar``, built with the proxy, such as
///   Continue and Skip, and on the last page the app's own action.
/// - `complete`: what the template runs when people go on from the last page, such as closing onboarding.
///
/// ```swift
/// OnboardingTemplate(page: $onboarding.page) {
///     IntroPage()
///     FeaturesPage()
/// } finalPage: { _ in
///     if onboarding.asksForNotifications {
///         NotificationsPrompt()
///     }
/// } bar: { pager in
///     ActionBar(
///         primary: BarAction("Continue") { pager.next() },
///         secondary: pager.isLast ? nil : BarAction("Skip") { pager.skip() }
///     )
/// } complete: {
///     onboarding.finish()
/// }
/// ```
///
/// Continue goes on one page, and from the last page completes; Skip goes straight to the last page, so people still
/// see what the app asks of them. Each move is animated in the theme's standard motion; a move on the indicator goes
/// straight to the page, as scrubbing across it shouldn't animate every page on the way. Where motion is reduced, the
/// pages hold still and cross-fade as they scroll, by a swipe or a move, instead of sliding.
///
/// VoiceOver reads the template as a container: the page that shows, the indicator, "Page, 2 of 4", which a swipe up or
/// down moves, and the bar. The pages beside it are hidden from VoiceOver until they show. The template writes to the
/// log under "ui.onboarding-template": at notice when it appears and goes; at debug each page it shows, by its index;
/// and at info when people skip, with the page they left, and when they complete. Never what a page says. The
/// indicator writes its own moves, as a page indicator does under "ui.page-indicator", and the bar its own taps.
///
/// Don't use it for a task people fill in step by step, which takes a ``StepFlowTemplate``, or for a sign-in, which
/// takes a ``SignInTemplate``.
///
/// - Made of: the template frame, a scroll view that pages, each page in the templates' centred column, and a
///   ``PageIndicator`` over the bar.
/// - Used by: an app's first-run pages, what's-new pages and feature tours.
public struct OnboardingTemplate<Pages: View, FinalPage: View, Bar: View>: View {
    private let page: Binding<Int>
    private let pages: Pages
    private let finalPage: (OnboardingProxy) -> FinalPage
    private let bar: (OnboardingProxy) -> Bar
    private let complete: @MainActor () -> Void

    /// Creates an onboarding.
    ///
    /// - Parameters:
    ///   - page: The page that shows, from 0, which the template moves as people swipe or go on; one past the pages
    ///     shows as the last.
    ///   - pages: The app's pages, each top-level view one page, such as what the app does and its main features.
    ///   - finalPage: The page people end on, after the app's pages, such as a permission prompt or a call to action,
    ///     one page however many views make it up; none by default, or nothing, as from an `if` that's false, when the
    ///     last of `pages` is the last page.
    ///   - bar: What people do on each page, pinned at the bottom, built with the proxy, such as an ``ActionBar`` with
    ///     Continue and Skip, which draws its own surface. None by default.
    ///   - complete: What the template runs when people go on from the last page.
    public init(
        page: Binding<Int>,
        @ViewBuilder pages: () -> Pages,
        @ViewBuilder finalPage: @escaping (OnboardingProxy) -> FinalPage = { _ in EmptyView() },
        @ViewBuilder bar: @escaping (OnboardingProxy) -> Bar = { _ in EmptyView() },
        complete: @escaping @MainActor () -> Void
    ) {
        self.page = page
        self.pages = pages()
        self.finalPage = finalPage
        self.bar = bar
        self.complete = complete
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The onboarding.
    public var body: some View {
        Group(subviews: pages) { appPages in
            // The final page is built with the proxy it has wherever it draws: one more page than the app's.
            Group(subviews: finalPage(proxy(count: appPages.count + 1))) { lastPage in
                let count = OnboardingTemplateLook.count(pages: appPages.count, hasFinalPage: !lastPage.isEmpty)
                let proxy = proxy(count: count)
                TemplateScreen(OnboardingTemplateEvents.self) { arrangement in
                    VStack(spacing: 0) {
                        OnboardingPager(
                            position: position(count: count),
                            current: proxy.page,
                            width: arrangement.width,
                            inset: arrangement.readableInset(in: arrangement.width)
                        ) {
                            ForEach(appPages) { page in
                                page
                            }
                            if !lastPage.isEmpty {
                                // One page, however many views the app made it of.
                                VStack(spacing: theme.spacing.large) {
                                    lastPage
                                }
                            }
                        }
                        PageIndicator(count: count, selection: selection(count: count))
                            .padding(.vertical, theme.spacing.small)
                    }
                } bottom: {
                    bar(proxy)
                }
                .onChange(of: proxy.page, initial: true) { _, page in
                    OnboardingTemplateEvents(log: log).page(page)
                }
            }
        }
    }

    /// The proxy the final page and the bar are given, moving the app's page through `count` pages.
    private func proxy(count: Int) -> OnboardingProxy {
        let events = OnboardingTemplateEvents(log: log)
        let animation = theme.motion.animation(.standard)
        let page = page
        let complete = complete
        let current: @MainActor () -> Int = { OnboardingTemplateLook.clamped(page.wrappedValue, count: count) }
        return OnboardingProxy(
            count: count,
            page: current,
            next: {
                switch OnboardingTemplateLook.next(after: current(), count: count) {
                case .page(let next):
                    withAnimation(animation) { page.wrappedValue = next }
                case .complete:
                    events.completed()
                    complete()
                }
            },
            skip: {
                let from = current()
                guard let last = OnboardingTemplateLook.skip(from: from, count: count) else { return }
                events.skipped(atPage: from)
                withAnimation(animation) { page.wrappedValue = last }
            }
        )
    }

    /// The pager's position: the app's page, kept within the pages, set as people swipe.
    private func position(count: Int) -> Binding<Int?> {
        let page = page
        return Binding(
            get: { OnboardingTemplateLook.clamped(page.wrappedValue, count: count) },
            set: { shown in
                if let shown { page.wrappedValue = shown }
            }
        )
    }

    /// The indicator's selection: the app's page, kept within the pages, set as people tap, scrub or swipe on it,
    /// without animating every page on the way.
    private func selection(count: Int) -> Binding<Int> {
        let page = page
        return Binding(
            get: { OnboardingTemplateLook.clamped(page.wrappedValue, count: count) },
            set: { page.wrappedValue = $0 }
        )
    }
}

/// What an onboarding's final page and bar act with: the page that shows, how many there are, and going on and
/// skipping.
///
/// The template gives the final page and the bar one as it draws them. Going on from the last page completes the
/// onboarding; skipping goes to the last page, and does nothing there.
@MainActor
public struct OnboardingProxy {
    private let current: @MainActor () -> Int
    private let goNext: @MainActor () -> Void
    private let goSkip: @MainActor () -> Void

    /// How many pages there are: the app's, and the final page where it draws something.
    public let count: Int

    /// A proxy through `count` pages, reading the page that shows from `page`, going on with `next` and skipping with
    /// `skip`.
    init(
        count: Int,
        page: @escaping @MainActor () -> Int,
        next: @escaping @MainActor () -> Void,
        skip: @escaping @MainActor () -> Void
    ) {
        self.count = count
        current = page
        goNext = next
        goSkip = skip
    }

    /// The page that shows, from 0.
    public var page: Int {
        current()
    }

    /// Whether the last page shows, where the bar shows the app's own last action and Skip has nowhere to go.
    public var isLast: Bool {
        page >= count - 1
    }

    /// Goes on to the next page, in the theme's motion, or, from the last page, completes the onboarding.
    public func next() {
        goNext()
    }

    /// Goes to the last page, in the theme's motion, so people still see what the app asks of them; on the last page,
    /// does nothing.
    public func skip() {
        goSkip()
    }
}

/// The pages, side by side in a scroll view that pages a page at a time, each in the templates' centred column; the
/// page that shows is the one VoiceOver reads. Where motion is reduced, the pages hold still and fade as they scroll.
private struct OnboardingPager<Content: View>: View {
    let position: Binding<Int?>
    let current: Int
    /// The pager's width: a page's.
    let width: CGFloat
    let inset: CGFloat
    @ViewBuilder let content: Content

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                Group(subviews: content) { pages in
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        TemplateCentredColumn(inset: inset) {
                            page
                                .padding(.vertical, theme.spacing.xLarge)
                        }
                        .containerRelativeFrame(.horizontal)
                        .modifier(OnboardingPageFade(isOn: theme.motion.fadesTransitions, width: width))
                        .viewAccessibility(OnboardingTemplateLook.page(isCurrent: index == current))
                        .id(index)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.never)
        .scrollPosition(id: position)
    }
}

/// Where motion is reduced, holds a page where the page that shows sits and fades it by how far it has scrolled out,
/// as the system's scroll transition measures it toward the leading or the trailing edge, so the pages cross-fade
/// instead of sliding, with the finger or with a move, in either direction.
private struct OnboardingPageFade: ViewModifier {
    let isOn: Bool
    /// A page's width.
    let width: CGFloat

    func body(content: Content) -> some View {
        if isOn {
            content.scrollTransition(.interactive(timingCurve: .linear), axis: .horizontal) { [width] effect, phase in
                let fade = OnboardingTemplateLook.fade(progress: phase.value, width: width)
                return effect.offset(x: fade.shift).opacity(fade.opacity)
            }
        } else {
            content
        }
    }
}

/// An onboarding's rules: how many pages there are, where going on and skipping lead, how a page fades where motion is
/// reduced, and what VoiceOver reads of each page. Pure value code, which writes nothing to the log.
enum OnboardingTemplateLook {
    /// Where going on leads.
    enum Move: Hashable, Sendable {
        /// To the page at this index.
        case page(Int)
        /// Past the last page: the onboarding completes.
        case complete
    }

    /// How a page is drawn where motion is reduced, as the pager scrolls it: moved back by `shift`, so it holds where
    /// the page that shows sits, at `opacity`.
    struct Fade: Hashable, Sendable {
        /// How far the page is moved, in points, against how far it has scrolled.
        let shift: CGFloat
        /// How opaque the page is, from 0 to 1.
        let opacity: Double
    }

    /// How many pages there are: the app's `pages`, and the final page where it draws something.
    static func count(pages: Int, hasFinalPage: Bool) -> Int {
        pages + (hasFinalPage ? 1 : 0)
    }

    /// `page` kept within `count` pages; 0 with none.
    static func clamped(_ page: Int, count: Int) -> Int {
        min(max(page, 0), max(count - 1, 0))
    }

    /// Where going on from `page` of `count` leads: the next page, or, from the last page or past it, completing.
    static func next(after page: Int, count: Int) -> Move {
        let next = max(page, 0) + 1
        return next < count ? .page(next) : .complete
    }

    /// Where skipping from `page` of `count` leads: the last page, or nowhere from the last page or with none before
    /// it.
    static func skip(from page: Int, count: Int) -> Int? {
        let last = count - 1
        return page < last ? last : nil
    }

    /// How a page `progress` of the way out of the pager, toward its trailing edge where it's positive and its leading
    /// edge where it's negative, in a pager `width` points wide, is drawn where motion is reduced: moved back to where
    /// the page that shows sits, fully opaque there, and fading to nothing as it goes all the way out.
    static func fade(progress: Double, width: CGFloat) -> Fade {
        let progress = min(max(progress, -1), 1)
        return Fade(shift: -progress * width, opacity: 1 - abs(progress))
    }

    /// What VoiceOver reads of a page: its parts, in order, while it shows; nothing while it's beside the page that
    /// shows.
    static func page(isCurrent: Bool) -> ViewAccessibility {
        ViewAccessibility(isHidden: !isCurrent, element: .container)
    }
}

/// What an onboarding writes to the log, under "ui.onboarding-template", besides what every template writes: each page
/// it shows, a skip and completing. Page indexes only, never what a page says.
struct OnboardingTemplateEvents: TemplateEvents {
    /// The category an onboarding writes under.
    static let category = "ui.onboarding-template"

    let log: Log

    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The page at `index` shows, from 0: as the onboarding first shows, and as people swipe or move on.
    func page(_ index: Int) {
        log.debug("page index=\(index)")
    }

    /// People skipped from the page at `page` to the last page.
    func skipped(atPage page: Int) {
        log.info("skipped atPage=\(page)")
    }

    /// People went on from the last page: the onboarding is done.
    func completed() {
        log.info("completed")
    }
}
