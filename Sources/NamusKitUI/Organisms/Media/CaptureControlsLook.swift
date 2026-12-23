import NamusKitCore
import SwiftUI

/// How the flash over a camera's preview moves and reads, how the choice of photo or video shows and reads, and what
/// the controls' taps do.
///
/// Pure value code but the functions that run a tap, which write it to the log first.
enum CaptureControlsLook {
    /// The flash's mode after `mode`, as a tap moves it: off, on, automatic, then off again.
    static func next(after mode: FlashMode) -> FlashMode {
        switch mode {
        case .off: .on
        case .on: .automatic
        case .automatic: .off
        }
    }

    /// The flash button's symbol in `mode`: each mode its own, so it never shows by colour alone.
    static func symbol(of mode: FlashMode) -> String {
        switch mode {
        case .off: "bolt.slash.fill"
        case .on: "bolt.fill"
        case .automatic: "bolt.badge.automatic.fill"
        }
    }

    /// What VoiceOver hears of the flash button beside its name, "Flash": its mode, as the value.
    static func flashAccessibility(_ mode: FlashMode) -> ViewAccessibility {
        ViewAccessibility(value: .kit(words(of: mode)))
    }

    /// Moves `flash` on a mode, as a tap on its button does, writing the mode it chose to `events`.
    static func cycleFlash(_ flash: Binding<FlashMode>, events: CaptureControlsEvents) {
        let mode = next(after: flash.wrappedValue)
        events.flashChosen(mode)
        flash.wrappedValue = mode
    }

    /// What a tap on close does: writes it to `events`, then runs the app's `onClose`.
    static func close(events: CaptureControlsEvents, onClose: () -> Void) {
        events.closeTapped()
        onClose()
    }

    /// What a tap on flip does: writes it to `events`, then runs the app's `onFlip`.
    static func flip(events: CaptureControlsEvents, onFlip: () -> Void) {
        events.flipTapped()
        onFlip()
    }

    /// What a tap on the capture at `index` of `recent` does: writes its place to `events`, then runs the app's
    /// `onOpenRecent` with its identifier, so the app opens the capture tapped whatever its list holds by then.
    /// Nothing where `index` is outside `recent`.
    static func openRecent(
        _ index: Int,
        in recent: [GalleryItem],
        events: CaptureControlsEvents,
        onOpenRecent: (GalleryItem.ID) -> Void
    ) {
        guard recent.indices.contains(index) else { return }
        events.recentOpened(index: index)
        onOpenRecent(recent[index].id)
    }

    /// Whether the choice of photo or video shows: where the app gives a mode, and never while a video records, so the
    /// mode can't change in the middle of one.
    static func showsModes(hasMode: Bool, isRecording: Bool) -> Bool {
        hasMode && !isRecording
    }

    /// What VoiceOver hears of the choice of photo or video: the system's segments while it `isShown`; nothing while
    /// it's drawn hidden, its place kept, as while a video records.
    static func modesAccessibility(isShown: Bool) -> ViewAccessibility {
        ViewAccessibility(isHidden: !isShown)
    }

    /// `mode` as the choice sets it: a person's choice of the other mode is written to `events`, then set; choosing
    /// the mode already set writes nothing, and the app's own changes to `mode` pass by unwritten.
    static func modeBinding(_ mode: Binding<CaptureMode>, events: CaptureControlsEvents) -> Binding<CaptureMode> {
        Binding {
            mode.wrappedValue
        } set: { chosen in
            guard chosen != mode.wrappedValue else { return }
            events.modeChosen(chosen)
            mode.wrappedValue = chosen
        }
    }

    /// "Camera mode": the name of the choice of photo or video, which VoiceOver reads with it.
    static var modesName: LocalizedStringResource {
        LocalizedStringResource(
            "capture-mode.name",
            defaultValue: "Camera mode",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the choice under a camera's shutter between taking photos and recording videos.
                """
        )
    }

    /// A mode's name in the choice under the shutter: "Photo" or "Video".
    static func name(of mode: CaptureMode) -> LocalizedStringResource {
        switch mode {
        case .photo:
            LocalizedStringResource(
                "capture-mode.photo",
                defaultValue: "Photo",
                bundle: #bundle,
                comment: """
                    A camera's mode, under its shutter, beside Video: a tap on the shutter takes a photo. A noun, \
                    short enough for half of a narrow control.
                    """
            )
        case .video:
            LocalizedStringResource(
                "capture-mode.video",
                defaultValue: "Video",
                bundle: #bundle,
                comment: """
                    A camera's mode, under its shutter, beside Photo: a tap on the shutter starts a video and the \
                    next tap stops it. A noun, short enough for half of a narrow control.
                    """
            )
        }
    }

    /// "Flash": VoiceOver's name for the flash button, which shows only its symbol.
    static var flashWords: LocalizedStringResource {
        LocalizedStringResource(
            "Flash",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the button over a camera's preview that sets when the camera's flash fires: a \
                noun, the flash. Its mode, on, off or automatic, is read after it.
                """
        )
    }

    /// VoiceOver's words for `mode`, read after "Flash": "Off", "On" or "Auto".
    static func words(of mode: FlashMode) -> LocalizedStringResource {
        switch mode {
        case .off:
            LocalizedStringResource(
                "flash-mode.off",
                defaultValue: "Off",
                bundle: #bundle,
                comment: "Read by VoiceOver after Flash, on a camera's flash button: the flash never fires."
            )
        case .on:
            LocalizedStringResource(
                "flash-mode.on",
                defaultValue: "On",
                bundle: #bundle,
                comment: "Read by VoiceOver after Flash, on a camera's flash button: the flash fires for every photo."
            )
        case .automatic:
            LocalizedStringResource(
                "flash-mode.automatic",
                defaultValue: "Auto",
                bundle: #bundle,
                comment: """
                    Read by VoiceOver after Flash, on a camera's flash button: the camera fires the flash when the \
                    light is low. Short for automatic.
                    """
            )
        }
    }
}

/// What the controls over a camera's preview write to the log, under "ui.capture-controls": that they show and go, and
/// each tap on close, the flash, flip and a capture, and each choice of photo or video. Never a capture or what the
/// camera sees.
struct CaptureControlsEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.capture-controls"

    /// Events written to `log`, under the controls' category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The controls appeared over the camera.
    func shown() {
        log.notice("shown")
    }

    /// The controls went, with the camera.
    func dismissed() {
        log.notice("dismissed")
    }

    /// A person moved the flash to `mode`.
    func flashChosen(_ mode: FlashMode) {
        log.info("flashChosen mode=\(name: mode)")
    }

    /// A person chose `mode`, photo or video.
    func modeChosen(_ mode: CaptureMode) {
        log.info("modeChosen mode=\(name: mode)")
    }

    /// A person tapped close.
    func closeTapped() {
        log.info("closeTapped")
    }

    /// A person tapped flip.
    func flipTapped() {
        log.info("flipTapped")
    }

    /// A person opened the capture at `index`, from 0.
    func recentOpened(index: Int) {
        log.info("recentOpened index=\(index)")
    }
}
