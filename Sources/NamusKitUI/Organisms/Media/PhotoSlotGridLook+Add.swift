import NamusKitCore
import SwiftUI

/// The slots that add a photo or a video: which kinds the grid adds, what each slot shows, reads and writes.
extension PhotoSlotGridLook {
    /// The kinds the slots among `slots` add, in their order.
    static func addedKinds(in slots: [Slot]) -> [PhotoSlotGrid.Kind] {
        slots.compactMap { slot in
            if case .add(let kind) = slot { kind } else { nil }
        }
    }

    /// Runs the app's action for the slot that adds `kind`, and writes it with the kind.
    static func add(_ kind: PhotoSlotGrid.Kind, events: PhotoSlotGridEvents, onAdd: (PhotoSlotGrid.Kind) -> Void) {
        events.addTapped(kind: kind)
        onAdd(kind)
    }

    /// "Add Photo" or "Add video": the slot that adds `kind`.
    static func addWords(_ kind: PhotoSlotGrid.Kind) -> LocalizedStringResource {
        switch kind {
        case .photo:
            LocalizedStringResource(
                "Add Photo",
                bundle: #bundle,
                comment: """
                    The button in the first free place among a profile's or a listing's photos: adds a photo there.
                    """
            )
        case .video:
            LocalizedStringResource(
                "Add video",
                bundle: #bundle,
                comment: """
                    The button beside Add Photo among the photos and videos of a profile, a listing or a report: adds \
                    a video there.
                    """
            )
        }
    }

    /// The symbol on the slot that adds `kind`: a plus for a photo, as a grid of photos alone has always shown, and a
    /// video camera with a plus for a video.
    static func addSymbol(_ kind: PhotoSlotGrid.Kind) -> String {
        switch kind {
        case .photo: "plus"
        case .video: "video.badge.plus"
        }
    }

    /// What VoiceOver reads of the slot that adds `kind`: "Add Photo" or "Add video", a button, with "required" after
    /// it where the grid `isRequired`, as a required form field's label reads.
    static func addAccessibility(_ kind: PhotoSlotGrid.Kind, isRequired: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(isRequired ? .given(FormFieldLook.required(Text(addWords(kind)))) : .kit(addWords(kind))),
            minimumHitSide: HitArea.minimumSize
        )
    }
}
