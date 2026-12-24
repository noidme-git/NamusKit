import NamusKitCore
import NamusKitUI
import SwiftUI

/// What the pages write to the log, under "ui.page": from the shell, the page, its state and its theme as it appears,
/// each state and theme the shell switches to, and the page going; from a page, what a person does that no kit
/// component writes for it, as an app writes its own actions, such as clearing the filters from the empty grid or
/// choosing one of the requests' segments.
///
/// It names the page, its state and its theme by the kit's own case names, and never writes a page's words or the
/// accessibility settings the shell forces on: they can say something about a person's health.
struct PageEvents {
    /// The category its entries carry.
    static let category = "ui.page"

    private let log: Log

    /// Events written to `log`, under the shell's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// `page` appeared in `state`, drawn in `theme`.
    func appeared(_ page: PageSample, state: some PageState, theme: PageThemeChoice) {
        log.notice("""
            appeared page=\(name: page) state=\(name: state) family=\(name: theme.family) \
            appearance=\(name: theme.colorScheme)
            """)
    }

    /// The shell switched the page to `state`.
    func stateChanged(to state: some PageState) {
        log.debug("stateChanged state=\(name: state)")
    }

    /// The shell switched the page's theme family or appearance to `theme`.
    func themeChanged(to theme: PageThemeChoice) {
        log.debug("themeChanged family=\(name: theme.family) appearance=\(name: theme.colorScheme)")
    }

    /// `page` went.
    func disappeared(_ page: PageSample) {
        log.notice("disappeared page=\(name: page)")
    }

    /// A person cleared every filter from the page's own button, `count` of them applied; never which.
    func filtersCleared(count: Int) {
        log.info("filtersCleared count=\(count)")
    }

    /// A person chose the page's own segment at `index`, counting from the first; never its name.
    func segmentChosen(index: Int) {
        log.info("segmentChosen index=\(index)")
    }

    /// A person cleared their history of the products they viewed, `count` of them; never which.
    func historyCleared(count: Int) {
        log.info("historyCleared count=\(count)")
    }

    /// A person turned their history on or off, as `isOn` says: a setting changed.
    func historyToggled(isOn: Bool) {
        log.notice("historyToggled on=\(isOn)")
    }

    /// A person shared a saved list with `count` people; never which list, or whom.
    func listShared(count: Int) {
        log.info("listShared count=\(count)")
    }
}

/// Writes a page's events to the log from the environment: as the page appears, as the shell switches its state or
/// its theme, and as it goes.
///
/// Not `logsShowing(_:as:)`, which writes one change of everything a view shows and goes without a name: a page names
/// itself as it goes, so a log of several pages reads plainly, and a switch of state is told apart from one of theme.
struct PageLogging<Shown: PageState>: ViewModifier {
    let page: PageSample
    let state: Shown
    let theme: PageThemeChoice

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .onAppear {
                PageEvents(log: log).appeared(page, state: state, theme: theme)
            }
            .onChange(of: state) { _, state in
                PageEvents(log: log).stateChanged(to: state)
            }
            .onChange(of: theme) { _, theme in
                PageEvents(log: log).themeChanged(to: theme)
            }
            .onDisappear {
                PageEvents(log: log).disappeared(page)
            }
    }
}
