import SwiftUI

/// Whether a view holds controls that VoiceOver reaches one at a time, such as a poll's options or a voice message's
/// player: what the kit's parts that hold them tell the views around them, so a view that reads what it holds as one
/// element, such as a ``Bubble``, keeps them apart instead. True while any view below holds some.
struct HoldsControlsKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension View {
    /// Tells the views around this one that it holds controls VoiceOver reaches one at a time, where `holds`: so a
    /// view that reads what it holds as one element, such as a ``Bubble``, keeps them apart. A part inside that holds
    /// some still says so where this one doesn't.
    ///
    /// - Used by: ``PollCard``, ``VoiceClipPlayer`` and ``MediaMosaic``; ``TransferOverlay`` while it draws its button,
    ///   beside the file's or the picture's own; ``SharedContactCard`` while it offers actions; ``OfferCard`` while it
    ///   offers answers; and ``LocationCard`` while it offers Stop sharing.
    func holdsControls(_ holds: Bool = true) -> some View {
        transformPreference(HoldsControlsKey.self) { $0 = $0 || holds }
    }

    /// Keeps `holds` at whether this view holds controls VoiceOver reaches one at a time, as the parts in it say.
    func hearsHeldControls(_ holds: Binding<Bool>) -> some View {
        onPreferenceChange(HoldsControlsKey.self) { heard in
            holds.wrappedValue = heard
        }
    }
}
