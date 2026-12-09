#if os(iOS)
import AVFoundation
@preconcurrency import CallKit
import Foundation
import NamusKitCore

// MARK: - CallKit's delegate, on the main queue

extension CallKitSystem: CXProviderDelegate {
    /// The system's call service restarted: every call and action is gone.
    public nonisolated func providerDidReset(_ provider: CXProvider) {
        MainActor.assumeIsolated {
            // The center the reset is handed to warns of it; this notes what the system drops of its own.
            log.debug("The system's call service reset: every call and held Accept is dropped")
            heldAnswers.removeAll().forEach { $0.drop() }
            outgoingCalls.removeAll()
            appCalls.removeAll()
            systemHeldCalls.removeAll()
            discardedCalls.removeAll()
            applyRecents()
            _ = perform(.reset)
        }
    }

    /// The system started this device's call, which it shows connecting.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        MainActor.assumeIsolated {
            let id = action.callUUID
            guard let call = outgoingCalls[id] else {
                log.warning("CallKit started call \(redacted: id), which the app isn't making: failed")
                forget(id)
                action.fail()
                return
            }
            guard perform(.start(id)) else {
                // The center warns of a start it refuses.
                log.debug("Failed CallKit's start of call \(redacted: id): the app refused it")
                forget(id)
                action.fail()
                return
            }
            log.debug("CallKit started call \(redacted: id)")
            action.fulfill()
            // The screen names the call as the app does, rather than by its handle.
            provider.reportCall(with: id, updated: Self.update(for: call))
        }
    }

    /// The person answered: the Accept is held until the call connects.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        MainActor.assumeIsolated {
            if perform(.answer(action.callUUID)) {
                holdAnswer(action)
            } else {
                log.debug("Failed CallKit's answer of call \(redacted: action.callUUID): the app refused it")
                action.fail()
            }
        }
    }

    /// The person ended or declined the call.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        MainActor.assumeIsolated {
            let id = action.callUUID
            log.debug("CallKit ends call \(redacted: id)")
            forget(id)
            _ = perform(.end(id))
            action.fulfill()
        }
    }

    /// The call goes on hold or comes off it: the person's choice, the app's request, or the system's for another
    /// call. A hold for a call that isn't the app's, such as a phone call, is taken back once that call is over.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        MainActor.assumeIsolated {
            let id = action.callUUID
            let isDone = perform(.setHeld(id, isOnHold: action.isOnHold))
            if !action.isOnHold {
                systemHeldCalls.remove(id)
            } else if isDone, HeldCallRecovery.isHeldForOtherCall(
                id,
                appCalls: appCalls.union(discardedCalls),
                observed: observedCalls
            ) {
                log.info("Call \(redacted: id) is held for a call that isn't the app's")
                systemHeldCalls.insert(id)
            }
            if isDone {
                action.fulfill()
            } else {
                log.debug("""
                    Failed CallKit's \(public: action.isOnHold ? "hold" : "resume") of call \(redacted: id): the app \
                    refused it
                    """)
                action.fail()
            }
        }
    }

    /// The person muted or unmuted the call.
    public nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        MainActor.assumeIsolated {
            if perform(.setMuted(action.callUUID, isMuted: action.isMuted)) {
                action.fulfill()
            } else {
                log.debug("Failed CallKit's mute of call \(redacted: action.callUUID): the app refused it")
                action.fail()
            }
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
        MainActor.assumeIsolated {
            if let answer = action as? CXAnswerCallAction {
                heldAnswers.release(answer.callUUID)?.drop()
            }
            log.warning("CallKit's \(public: String(describing: type(of: action))) timed out")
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
            guard !systemHeldCalls.isEmpty, hasEnded, !systemHeldCalls.contains(id) else { return }
            log.debug("Another call on the device ended: held calls come off hold shortly if none is left")
            Task { [weak self] in
                do {
                    try await Task.sleep(for: Self.resumeDelay)
                } catch {
                    return
                }
                self?.resumeSystemHeldCalls()
            }
        }
    }
}
#endif
