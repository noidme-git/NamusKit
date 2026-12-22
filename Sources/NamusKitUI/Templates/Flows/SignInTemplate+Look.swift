import NamusKitCore
import SwiftUI

/// A sign-in's rules: where an accepted step goes, when Back shows, what a submit does, how it ends and what the
/// template does then, when the alternatives take taps and what VoiceOver reads of them and of the consent's line,
/// and its words. Pure value code, but for the events it's handed.
enum SignInTemplateLook {
    /// What a submit does.
    enum Start: Hashable, Sendable {
        /// Nothing: a submit is already running.
        case ignored
        /// It doesn't submit: people haven't agreed to what the app asks.
        case refused
        /// It starts the app's submit.
        case started
    }

    /// How the app's submit ended.
    enum Ending: Hashable, Sendable {
        /// The app accepted the step.
        case accepted
        /// The app refused it, for this reason.
        case rejected(SignInRejection)
        /// It failed, such as for want of a connection.
        case failed
        /// It was cancelled, as it is when the screen goes.
        case cancelled
    }

    /// What the template does once the app's submit has ended.
    enum Settlement: Hashable, Sendable {
        /// Nothing more.
        case nothing
        /// Moves on to this step.
        case moveOn(SignInStep)
        /// Hands the fields the app's reason for refusing the step, plays the warning haptic, and, where the field
        /// doesn't say so itself, moves VoiceOver to the step's field.
        case refuse(SignInRejection, focusesField: Bool)
        /// Tells the fields the submit failed, plays the warning haptic, and moves VoiceOver to the step's field.
        case fail
    }

    /// The step after `step` once the app accepts it: the code after the identifier; nil after the code, where the
    /// next move is the app's.
    static func next(after step: SignInStep) -> SignInStep? {
        switch step {
        case .identifier: .code
        case .code: nil
        }
    }

    /// Whether Back shows on `step`: on the code, to go back to the identifier.
    static func showsBack(on step: SignInStep) -> Bool {
        step == .code
    }

    /// What a submit of `step` does, while a submit runs or not, where people agreed (`hasConsent`) or the app asks
    /// nothing (nil), writing to `events`: a submit while one runs is written nowhere; any other is written, and a
    /// refusal for want of consent on the identifier step is written as one.
    static func start(
        _ step: SignInStep,
        hasConsent: Bool?,
        isSubmitting: Bool,
        events: SignInTemplateEvents
    ) -> Start {
        guard !isSubmitting else { return .ignored }
        events.submitted(step)
        guard step != .identifier || hasConsent != false else {
            events.rejected(step, reason: .consentMissing)
            return .refused
        }
        return .started
    }

    /// Runs the app's `submit` of `step` and writes how it ended to `events`: a refusal with its reason, a failure
    /// with the error's type and case. An accepted step writes nothing here, since the step it moves to is written,
    /// and a cancelled one writes nothing, however the app reports it (``AwaitedWork/wasCancelled(_:)``).
    @MainActor
    static func run(
        _ step: SignInStep,
        events: SignInTemplateEvents,
        submit: @MainActor (SignInStep) async throws -> Void
    ) async -> Ending {
        do {
            try await submit(step)
            return .accepted
        } catch {
            guard !AwaitedWork.wasCancelled(error) else { return .cancelled }
            guard let rejection = error as? SignInRejection else {
                events.failed(step, error)
                return .failed
            }
            events.rejected(step, reason: rejection)
            return .rejected(rejection)
        }
    }

    /// What the template does once the app's submit of `submitted` has ended as `ending`, with people now on `current`:
    /// nothing where they left the step while it ran, as by going back from the code, since what the app said of the
    /// code isn't the identifier's; it's written all the same. A refused code leaves VoiceOver where it is: the code
    /// field says it wasn't accepted itself, which a move would cut short.
    static func settle(_ ending: Ending, of submitted: SignInStep, on current: SignInStep) -> Settlement {
        guard current == submitted else { return .nothing }
        switch ending {
        case .accepted:
            return next(after: submitted).map(Settlement.moveOn) ?? .nothing
        case .rejected(let reason):
            return .refuse(reason, focusesField: submitted != .code)
        case .failed:
            return .fail
        case .cancelled:
            return .nothing
        }
    }

    /// Whether the alternatives take taps: once people agreed, where the app asks them to (`hasConsent`), and always
    /// where it asks nothing (nil).
    static func alternativesEnabled(hasConsent: Bool?) -> Bool {
        hasConsent != false
    }

    /// Apple's sign-in and passkey buttons: while people haven't agreed to what the app asks (`hasConsent` false),
    /// they take no taps, and VoiceOver says why after each, "Agree to continue."; once they have, or where the app
    /// asks nothing (nil), each is read as it is.
    static func alternatives(hasConsent: Bool?) -> ViewAccessibility {
        ViewAccessibility(hint: alternativesEnabled(hasConsent: hasConsent) ? nil : .kit(consentNeededWords))
    }

    /// "Agree to continue." under the consent checkbox, once a submit was refused for want of it: one element,
    /// which VoiceOver moves to.
    static let consentNeeded = ViewAccessibility.reading(.kit(consentNeededWords))

    /// "Agree to continue.": under the consent checkbox, once a submit was refused because it was off.
    static var consentNeededWords: LocalizedStringResource {
        LocalizedStringResource(
            "sign-in-template.consent-needed",
            defaultValue: "Agree to continue.",
            bundle: #bundle,
            comment: """
                Under a checkbox on a sign-in screen, such as agreeing to the terms, after people tried to go on \
                without ticking it.
                """
        )
    }
}

/// What a sign-in template writes to the log, under "ui.sign-in-template": the entries every template writes, each
/// step as it's first shown and changes, each submit, each refusal with its reason, and each failure with its error's
/// type and case.
struct SignInTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.sign-in-template"

    let log: Log

    /// Events written to `log`, under the sign-in template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The sign-in showed `step`, as it was first drawn or as it changed.
    func step(_ step: SignInStep) {
        log.notice("step step=\(name: step)")
    }

    /// People submitted `step`.
    func submitted(_ step: SignInStep) {
        log.info("submitted step=\(name: step)")
    }

    /// A submit of `step` was refused, for `reason`.
    func rejected(_ step: SignInStep, reason: SignInRejection) {
        log.warning("rejected step=\(name: step) reason=\(name: reason)")
    }

    /// A submit of `step` failed with `error`.
    func failed(_ step: SignInStep, _ error: any Error) {
        log.error("failed step=\(name: step) error=\(error)")
    }
}
