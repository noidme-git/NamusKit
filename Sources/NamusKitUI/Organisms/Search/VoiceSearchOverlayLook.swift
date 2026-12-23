import NamusKitCore
import SwiftUI

/// What a voice search overlay shows in each phase, where VoiceOver goes, and what its buttons do.
///
/// Pure value code but ``shown(_:events:)``, ``stop(events:action:)``, ``cancel(events:action:)``,
/// ``retry(events:action:)`` and ``chooseLanguage(_:in:events:)``, which write to the log.
enum VoiceSearchOverlayLook {
    /// A part the overlay shows under a phase's words.
    enum Part: Hashable, Sendable {
        /// The levels as they come, as bars.
        case bars
        /// The app's stop button.
        case stop
        /// The system's spinner.
        case spinner
        /// Try Again.
        case retry
        /// The app's own view, in place of the phase's words.
        case denied
    }

    /// The parts `kind` shows: the bars and Stop while listening and hearing, a spinner while processing, Try Again
    /// after no speech or a failure, and the app's view while denied.
    static func parts(of kind: VoiceSearchPhase.Kind) -> [Part] {
        switch kind {
        case .listening, .hearing: [.bars, .stop]
        case .processing: [.spinner]
        case .noSpeech, .failed: [.retry]
        case .denied: [.denied]
        }
    }

    /// Whether VoiceOver moves to the words of `kind` as it starts, so they're read once: every phase's but hearing's,
    /// whose transcript changes as people speak and is read when they go to it, and denied's, whose view is the app's.
    static func movesFocus(to kind: VoiceSearchPhase.Kind) -> Bool {
        switch kind {
        case .listening, .processing, .noSpeech, .failed: true
        case .hearing, .denied: false
        }
    }

    /// The levels the bars show, as they come, under `motion`; nil where motion is reduced, by Reduce Motion or by the
    /// theme, so the bars stand still.
    static func liveLevels(_ levels: [Double], motion: Theme.MotionStyle) -> [Double]? {
        motion == .reduced ? nil : levels
    }

    /// Writes `kind` to `events` as it shows, and, for denied, the warning that the app may not listen.
    static func shown(_ kind: VoiceSearchPhase.Kind, events: VoiceSearchOverlayEvents) {
        events.phase(kind)
        if kind == .denied {
            events.denied()
        }
    }

    /// What Stop does: writes it to `events`, then runs the app's `action`.
    @MainActor
    static func stop(events: VoiceSearchOverlayEvents, action: () -> Void) {
        events.stopped()
        action()
    }

    /// What Close and VoiceOver's escape do: writes it to `events`, then runs the app's `action`.
    @MainActor
    static func cancel(events: VoiceSearchOverlayEvents, action: () -> Void) {
        events.cancelled()
        action()
    }

    /// What Try Again does: writes it to `events`, then runs the app's `action`.
    @MainActor
    static func retry(events: VoiceSearchOverlayEvents, action: () -> Void) {
        events.retried()
        action()
    }

    /// What choosing the app's language `id` among `items` does: writes its place to `events`, then runs it; nothing
    /// where the items no longer hold it, so languages that changed never run one in place of another.
    @MainActor
    static func chooseLanguage(_ id: MenuAction.ID, in items: [MenuAction], events: VoiceSearchOverlayEvents) {
        items.run(id) { events.languageChosen(index: $0) }
    }

    /// What VoiceOver hears of the overlay as a whole: its parts keep their own words, and escape, its two-finger
    /// scrub, cancels, as Close does.
    static let accessibility = ViewAccessibility(
        element: .container,
        escape: ViewAccessibility.ActionValue(VoiceSearchOverlayAction.cancel)
    )
}

/// What VoiceOver's escape asks of a voice search overlay.
enum VoiceSearchOverlayAction: Hashable, Sendable {
    /// Stop the search and close the overlay.
    case cancel
}

/// What a voice search overlay writes to the log, under "ui.voice-search-overlay": each phase it shows, a denial, and
/// what people tap. Never what was heard, nor the app's words.
struct VoiceSearchOverlayEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.voice-search-overlay"

    /// Events written to `log`, under the overlay's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The overlay shows `kind`, as it appears or as the phase changes.
    func phase(_ kind: VoiceSearchPhase.Kind) {
        log.debug("phase name=\(public: kind.name)")
    }

    /// The app may not listen: the person hasn't allowed the microphone or speech recognition.
    func denied() {
        log.warning("denied")
    }

    /// A person tapped Stop.
    func stopped() {
        log.info("stopped")
    }

    /// A person closed the overlay, with Close or VoiceOver's escape.
    func cancelled() {
        log.info("cancelled")
    }

    /// A person tapped Try Again.
    func retried() {
        log.info("retried")
    }

    /// A person chose the language at `index` among the app's.
    func languageChosen(index: Int) {
        log.info("languageChosen index=\(index)")
    }
}
