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

    /// What choosing `action` does: writes it to `events`, then opens the form for reporting or asks before blocking.
    static func choose(_ action: Action, events: SafetyMenuEvents) -> Next {
        events.chosen(action)
        return switch action {
        case .report: .showForm
        case .block: .confirm
        }
    }

    /// Sends a report through the app's `report`: written as completed where it went, and as failed by the error's
    /// kind where it didn't, which then fails the form too, so it keeps what the person chose and wrote.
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
            events.failed(.report, error: error)
            throw error
        }
    }

    /// Blocks through the app's `perform`, and whether it went: written as completed, or as failed by the error's kind.
    @MainActor
    static func block(events: SafetyMenuEvents, perform: @MainActor () async throws -> Void) async -> Bool {
        do {
            try await perform()
            events.completed(.block)
            return true
        } catch {
            events.failed(.block, error: error)
            return false
        }
    }

    /// The report form closed: written as cancelled where nothing was sent.
    static func reportDismissed(hasReported: Bool, events: SafetyMenuEvents) {
        if !hasReported {
            events.cancelled(.report)
        }
    }

    /// What VoiceOver hears of the menu's button: "More options".
    static let labelAccessibility = ViewAccessibility(label: .words(.kit(labelWords)))

    /// The symbol on the menu's button: an ellipsis in a circle, as a menu of more actions shows.
    static let menuSymbol = "ellipsis.circle"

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

/// What a safety menu writes to the log, under "ui.safety-menu": actions chosen, a block confirmed, a block or a
/// report cancelled, each completed or failed, by the action's name. Never the person's name, the reason or the
/// details.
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

    /// A person left `action` before it was done: a block not confirmed, or a report form closed before sending.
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
