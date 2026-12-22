#if os(iOS)
import AVFoundation
@preconcurrency import CallKit
import Foundation
import NamusKitCore

// MARK: - CallKit's delegate, on the main queue

// Each action goes to the rules in CallKitSystem+Rules.swift, which answer it.
extension CallKitSystem: CXProviderDelegate {
    /// The system's call service restarted: every call and action is gone.
    public nonisolated func providerDidReset(_ provider: CXProvider) {
        MainActor.assumeIsolated {
            systemDidReset()
        }
    }

    /// The system started this device's call, which it shows connecting.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        MainActor.assumeIsolated {
            performStart(action.callUUID, action: action)
        }
    }

    /// The person answered: the Accept is held until the call connects.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        MainActor.assumeIsolated {
            performAnswer(action.callUUID, answer: action)
        }
    }

    /// The person ended or declined the call.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        MainActor.assumeIsolated {
            performEnd(action.callUUID, action: action)
        }
    }

    /// The call goes on hold or comes off it: the person's choice, the app's request, or the system's for another
    /// call.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        MainActor.assumeIsolated {
            performSetHeld(action.callUUID, isOnHold: action.isOnHold, action: action)
        }
    }

    /// The person muted or unmuted the call.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        MainActor.assumeIsolated {
            performSetMuted(action.callUUID, isMuted: action.isMuted, action: action)
        }
    }

    /// Keypad tones aren't supported: refused at once.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXPlayDTMFCallAction) {
        MainActor.assumeIsolated {
            log.debug("Refused keypad tones: calls don't take them")
        }
        action.fail()
    }

    /// Merging calls isn't supported: refused at once.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXSetGroupCallAction) {
        MainActor.assumeIsolated {
            log.debug("Refused merging calls: calls aren't grouped")
        }
        action.fail()
    }

    /// An action wasn't answered in time, such as one that reached the app while the system had it suspended. A
    /// held Accept that timed out is dropped: it's neither fulfilled nor failed.
    public nonisolated func provider(_ provider: CXProvider, timedOutPerforming action: CXAction) {
        let name = String(describing: type(of: action))
        let answered = (action as? CXAnswerCallAction)?.callUUID
        MainActor.assumeIsolated {
            actionTimedOut(name, answerOf: answered)
        }
    }

    /// The system activated the app's audio session: call audio can start.
    public nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated {
            log.debug("CallKit activated the audio session")
            _ = perform(.activateAudio)
        }
    }

    /// The system deactivated the app's audio session: call audio stops.
    public nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated {
            log.debug("CallKit deactivated the audio session")
            _ = perform(.deactivateAudio)
        }
    }
}

// MARK: - The device's other calls, on the main queue

extension CallKitSystem: CXCallObserverDelegate {
    /// Another call on the device ended: once none is left, a call the system held for one comes off hold.
    public nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        let id = call.uuid
        let hasEnded = call.hasEnded
        MainActor.assumeIsolated {
            observedCallChanged(id, hasEnded: hasEnded)
        }
    }
}
#endif
