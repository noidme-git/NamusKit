import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

/// The drives of the templates that take the screen for one purpose: an outcome, a sign-in, a call, a deck of
/// cards, a conversation, an onboarding, a lock, a code to share, photos about to be sent and a place picker.
extension LogCoverageTests {
    /// Draws an ``OutcomeTemplate`` pending, then settled, then gone; then refreshes it through the seam its wait
    /// calls.
    static func driveOutcomeTemplate(_ log: Log) -> [Written] {
        func outcome(_ status: OutcomeStatus, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                OutcomeTemplate(appText, status: status, detail: Text(verbatim: appText)) {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(outcome(.pending))
        stage.show(outcome(.success))
        stage.show(outcome(.success, isShown: false))
        OutcomeTemplateEvents(log: log).refreshed(.success)
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "outcome status=pending"),
            Written(.notice, "outcome status=success"),
            Written(.notice, "disappeared"),
            Written(.debug, "refreshed status=success")
        ]
    }

    /// Draws a ``SignInTemplate`` on its identifier, then its code, then gone; then submits without consent, and ends
    /// a submit refused and one failed, through the seams its bar and its submit call.
    static func driveSignInTemplate(_ log: Log) -> [Written] {
        func signIn(_ step: SignInStep, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                SignInTemplate(step: .constant(step)) { _ in
                    Text(verbatim: appText)
                } code: { _ in
                    Text(verbatim: appText)
                } submit: { _ in }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(signIn(.identifier))
        stage.show(signIn(.code))
        stage.show(signIn(.code, isShown: false))
        let events = SignInTemplateEvents(log: log)
        _ = SignInTemplateLook.start(.identifier, hasConsent: false, isSubmitting: false, events: events)
        events.rejected(.code, reason: .wrongCode)
        events.failed(.code, CoverageFailure.offline)
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "step step=identifier"),
            Written(.notice, "step step=code"),
            Written(.notice, "disappeared"),
            Written(.info, "submitted step=identifier"),
            Written(.warning, "rejected step=identifier reason=consentMissing"),
            Written(.warning, "rejected step=code reason=wrongCode"),
            Written(.error, "failed step=code error=CoverageFailure.offline")
        ]
    }

    /// Draws a ``CallTemplate`` ringing out, then connected, then made small and full again, then gone.
    static func driveCallTemplate(_ log: Log) -> [Written] {
        func call(_ phase: CallPhase, isMinimized: Bool = false, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                CallTemplate(phase: phase, isMinimized: .constant(isMinimized)) {
                    Text(verbatim: appText)
                } header: {
                    Text(verbatim: appText)
                } minimizedTile: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 844)
            }
            .log(log)
        }
        let stage = Stage(call(.outgoing))
        stage.show(call(.connected))
        stage.show(call(.connected, isMinimized: true))
        stage.show(call(.connected))
        stage.show(call(.connected, isShown: false))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "callPhase phase=outgoing"),
            Written(.notice, "callPhase phase=connected"),
            Written(.notice, "minimized"),
            Written(.notice, "disappeared"),
            Written(.notice, "restored"),
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``DiscoveryTemplate`` loading, then with its cards, then with none left, then gone.
    static func driveDiscoveryTemplate(_ log: Log) -> [Written] {
        func discovery(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                DiscoveryTemplate(phase: phase) {
                    Text(verbatim: appText)
                } header: {
                    Text(verbatim: appText)
                } empty: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 844)
            }
            .log(log)
        }
        let stage = Stage(discovery(.loading))
        stage.show(discovery(.loaded))
        stage.show(discovery(.empty))
        stage.show(discovery(.empty, isShown: false))
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.notice, "phaseChanged phase=empty"),
            Written(.notice, "stackEmptied"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``ConversationTemplate`` loading, then with its items, then gone; then leaves the newest, jumps back
    /// and asks for older items through the seams its timeline and proxy call.
    static func driveConversationTemplate(_ log: Log) -> [Written] {
        func conversation(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                ConversationTemplate(items: [1, 2], phase: phase) { item, _ in
                    Text(verbatim: "\(appText) \(item)")
                } banners: {
                    Text(verbatim: appText)
                } composer: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 844)
            }
            .log(log)
        }
        let stage = Stage(conversation(.loading))
        stage.show(conversation(.loaded))
        stage.show(conversation(.loaded, isShown: false))
        let events = ConversationTemplateEvents(log: log)
        events.keptToNewest(isOn: false)
        events.jumped(target: .newest)
        events.keptToNewest(isOn: true)
        TemplatePager().endAppeared(count: 0, loadMore: {}, events: events)
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.notice, "disappeared"),
            Written(.debug, "keptToNewest isOn=false"),
            Written(.info, "jumped target=newest"),
            Written(.debug, "keptToNewest isOn=true"),
            Written(.debug, "loadMoreRequested request=1")
        ]
    }

    /// Draws an ``OnboardingTemplate`` on its first page, then its second, then gone; then skips and completes through
    /// the seams its proxy calls.
    static func driveOnboardingTemplate(_ log: Log) -> [Written] {
        func onboarding(page: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                OnboardingTemplate(page: .constant(page)) {
                    Text(verbatim: appText)
                    Text(verbatim: appText)
                } complete: {}
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(onboarding(page: 0))
        stage.show(onboarding(page: 1))
        stage.show(onboarding(page: 1, isShown: false))
        let events = OnboardingTemplateEvents(log: log)
        events.skipped(atPage: 0)
        events.completed()
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.debug, "page index=0"),
            Written(.debug, "page index=1"),
            Written(.notice, "disappeared"),
            Written(.info, "skipped atPage=0"),
            Written(.info, "completed")
        ]
    }

    /// Draws a ``LockTemplate``, then gone; then taps to unlock, and ends an unlock unlocked, a passcode and a face
    /// refused, and one failed, through the seams its button and its unlock call.
    static func driveLockTemplate(_ log: Log) -> [Written] {
        func lock(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                LockTemplate { _ in
                    Text(verbatim: appText)
                } brand: {
                    Text(verbatim: appText)
                } unlock: { _ in false }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(lock())
        stage.show(lock(isShown: false))
        let events = LockTemplateEvents(log: log)
        _ = LockTemplateLook.start(.biometrics, isTapped: true, isUnlocking: false, events: events)
        events.unlocked(.biometrics)
        _ = LockTemplateLook.Refusals()
            .after(.refused, of: .passcode, events: events)
            .after(.refused, of: .biometrics, events: events)
        events.unlockFailed(.passcode, CoverageFailure.unavailable)
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "locked"),
            Written(.notice, "disappeared"),
            Written(.info, "unlockTapped method=biometrics"),
            Written(.info, "unlocked method=biometrics"),
            Written(.warning, "failedAttempt method=passcode count=1"),
            Written(.warning, "failedAttempt method=biometrics count=1"),
            Written(.error, "unlockFailed method=passcode error=CoverageFailure.unavailable")
        ]
    }

    /// Draws a ``ShareCodeTemplate``, then gone; then taps share and scan, confirms a reset and fails one, through the
    /// seams its buttons and its dialog call.
    static func driveShareCodeTemplate(_ log: Log) -> [Written] {
        func shareCode(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                ShareCodeTemplate(resetTitle: Text(verbatim: appText), resetMessage: Text(verbatim: appText)) {
                    Text(verbatim: appText)
                } link: {
                    Text(verbatim: appText)
                } reset: {}
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(shareCode())
        stage.show(shareCode(isShown: false))
        let events = ShareCodeTemplateEvents(log: log)
        ShareCodeTemplateLook.run(.share, events: events) {}
        ShareCodeTemplateLook.run(.scan, events: events) {}
        ShareCodeTemplateLook.reset(HeldValue(false).binding, events: events) {}
        events.resetFailed(CoverageFailure.offline)
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared"),
            Written(.info, "shareTapped"),
            Written(.info, "scanTapped"),
            Written(.info, "resetConfirmed"),
            Written(.error, "resetFailed error=CoverageFailure.offline")
        ]
    }

    /// Draws a ``MediaSendTemplate``, then gone; then changes an option, removes an item and sends, through the seams
    /// its proxy gives the app's slots.
    static func driveMediaSendTemplate(_ log: Log) -> [Written] {
        func mediaSend(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                MediaSendTemplate(itemCount: 2) {
                    Text(verbatim: appText)
                } caption: { _ in
                    Text(verbatim: appText)
                } recipients: {
                    Text(verbatim: appText)
                } send: {}
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(mediaSend())
        stage.show(mediaSend(isShown: false))
        let proxy = MediaSendProxy(itemCount: 2, events: MediaSendTemplateEvents(log: log), remove: { _ in }, send: {})
        proxy.option(0, isOn: .constant(false)).wrappedValue = true
        proxy.remove(at: 1)
        proxy.send()
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared"),
            Written(.info, "optionToggled index=0 isOn=true"),
            Written(.info, "itemRemoved index=1"),
            Written(.info, "sendTapped count=2")
        ]
    }

    /// Draws a ``PlacePickerTemplate``, then gone; then chooses a place and a live length, recentres and rests the map
    /// under the pin, through the seams its proxy and its recentre button call.
    static func drivePlacePickerTemplate(_ log: Log) -> [Written] {
        func picker(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                PlacePickerTemplate {
                    Text(verbatim: appText)
                } places: { _ in
                    Text(verbatim: appText)
                } recentre: {}
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(picker())
        stage.show(picker(isShown: false))
        let events = PlacePickerTemplateEvents(log: log)
        let proxy = PlacePickerProxy(events: events, choose: { _, _ in }, chooseLiveLength: { _ in }, pinMoved: {})
        proxy.choose(2, in: .nearby)
        proxy.chooseLiveLength(1)
        PlacePickerTemplateLook.recentre(events: events) {}
        proxy.movePin()
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared"),
            Written(.info, "placeChosen list=nearby index=2"),
            Written(.info, "liveLengthChosen index=1"),
            Written(.info, "recentred"),
            Written(.info, "pinMoved")
        ]
    }
}
