import NamusKitCore
import SwiftUI

/// What a safety menu offers, what its actions lead to, what VoiceOver hears of it, and its words.
enum SafetyMenuLook {
    /// The kit's own actions: the two every app with people in it needs.
    enum Action: Hashable, Sendable, CaseIterable {
        /// Reports the person, through the report form.
        case report
        /// Blocks the person, once confirmed.
        case block
    }

    /// What choosing an action leads to.
    enum Next: Hashable {
        /// The report form, in a sheet.
        case showForm
        /// The question before blocking.
        case confirm
    }

    /// The kit's actions the menu offers: Report always, and Block where the app can block.
    static func actions(canBlock: Bool) -> [Action] {
        canBlock ? [.report, .block] : [.report]
    }

    /// Whether `action` takes taps in the menu as `state` stands: Block not while the app blocks, so a person blocks
    /// once; Report always.
    static func isEnabled(_ action: Action, in state: SafetyMenuState) -> Bool {
        action != .block || !state.isBlocking
    }

    /// What choosing `action` does: writes it to `events`, then opens the form for reporting or asks before blocking.
    static func choose(_ action: Action, events: SafetyMenuEvents) -> Next {
        events.chosen(action)
        return switch action {
        case .report: .showForm
        case .block: .confirm
        }
    }

    /// Sends a report through the app's `report`: written as completed where it went, and as failed by the error's
    /// kind where it didn't, which then fails the form too, so it keeps what the person chose and wrote; a report the
    /// app cancelled writes nothing (``AwaitedWork/wasCancelled(_:)``), and is passed on to the sheet as it came.
    @MainActor
    static func submit(
        reasonID: String,
        details: String,
        events: SafetyMenuEvents,
        report: @MainActor (String, String) async throws -> Void
    ) async throws {
        do {
            try await report(reasonID, details)
            events.completed(.report)
        } catch {
            if !AwaitedWork.wasCancelled(error) {
                events.failed(.report, error: error)
            }
            throw error
        }
    }

    /// Blocks through the app's `perform`, and how it ended: written as completed, or as failed by the error's kind; a
    /// block the app cancelled writes nothing (``AwaitedWork/ending(of:failed:)``).
    @MainActor
    static func block(
        events: SafetyMenuEvents,
        perform: @MainActor () async throws -> Void
    ) async -> AwaitedWork.Ending {
        let ending = await AwaitedWork.ending(of: perform) { error in
            events.failed(.block, error: error)
        }
        if ending == .went {
            events.completed(.block)
        }
        return ending
    }

    /// What VoiceOver hears of the menu's button: "More options".
    static let labelAccessibility = ViewAccessibility(label: .words(.kit(labelWords)))

    /// The words for `action` in the menu.
    static func title(of action: Action) -> LocalizedStringResource {
        switch action {
        case .report: reportWords
        case .block: blockWords
        }
    }

    /// The symbol beside `action` in the menu.
    static func systemImage(of action: Action) -> String {
        switch action {
        case .report: "exclamationmark.bubble"
        case .block: "hand.raised"
        }
    }

    /// "More options": what VoiceOver calls the menu's button.
    static var labelWords: LocalizedStringResource {
        LocalizedStringResource(
            "More options",
            bundle: #bundle,
            comment: """
                What VoiceOver calls the button with an ellipsis on a person's profile or conversation that opens a \
                menu of actions about them, such as reporting or blocking them.
                """
        )
    }

    /// "Report…": the menu item that opens the report form; the ellipsis says more is asked before anything is sent.
    static var reportWords: LocalizedStringResource {
        LocalizedStringResource(
            "Report…",
            bundle: #bundle,
            comment: """
                The item in a person's menu that opens a form to report them to the app, such as for a fake profile \
                or abuse. The ellipsis says the form asks why before anything is sent.
                """
        )
    }

    /// "Block": the menu item that asks before blocking the person, and the dialog's button that blocks them.
    static var blockWords: LocalizedStringResource {
        LocalizedStringResource(
            "Block",
            bundle: #bundle,
            comment: """
                The item in a person's menu that asks before blocking them, and the button in that question that \
                blocks them, so they can no longer reach the person using the app.
                """
        )
    }

    /// "Block Asha?": the question the menu asks before blocking, naming the person as the app gives their name.
    static func blockQuestion(name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "Block \(name)?",
            bundle: #bundle,
            comment: """
                The title of the dialog that asks before blocking a person, with their name, such as Block Asha?, \
                over what blocking does and the buttons Block and Cancel.
                """
        )
    }
}

/// Where a safety menu's actions stand: whether its report's sheet shows, a block the app is running, and a failed
/// block the menu's alert says. One value, so the menu's items, its alert and its log agree.
struct SafetyMenuState: Hashable {
    /// Whether the report's sheet shows.
    var isReporting = false
    /// Whether the menu's alert says a block failed.
    var hasFailed = false
    /// Whether the app is blocking the person.
    private(set) var isBlocking = false

    /// Starts blocking, and whether it may: not while a block runs already.
    mutating func startBlocking() -> Bool {
        guard !isBlocking else { return false }
        isBlocking = true
        return true
    }

    /// The block ended as `ending`: a failure shows the menu's alert, after which the person can try again.
    mutating func endBlocking(_ ending: AwaitedWork.Ending) {
        isBlocking = false
        if ending == .failed {
            hasFailed = true
        }
    }
}

/// What a safety menu writes to the log, under "ui.safety-menu": actions chosen, a block confirmed or cancelled, each
/// action completed or failed, by the action's name. Never the person's name, the reason or the details.
struct SafetyMenuEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.safety-menu"

    /// Events written to `log`, under the menu's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose `action` in the menu.
    func chosen(_ action: SafetyMenuLook.Action) {
        log.info("chosen action=\(name: action)")
    }

    /// A person confirmed `action`.
    func confirmed(_ action: SafetyMenuLook.Action) {
        log.info("confirmed action=\(name: action)")
    }

    /// A person left `action` before it was done: a block not confirmed.
    func cancelled(_ action: SafetyMenuLook.Action) {
        log.info("cancelled action=\(name: action)")
    }

    /// The app did `action`.
    func completed(_ action: SafetyMenuLook.Action) {
        log.info("completed action=\(name: action)")
    }

    /// The app couldn't do `action`.
    func failed(_ action: SafetyMenuLook.Action, error: any Error) {
        log.error("failed action=\(name: action) error=\(error)")
    }
}
