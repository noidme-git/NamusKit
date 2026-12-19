import SwiftUI

extension ContainerValues {
    /// Whether a view reads a heading of its own to VoiceOver, such as a ``SectionHeader``, whose title is a heading
    /// and whose action isn't: a template that reads a section's header as a heading leaves such a header as it is,
    /// so its other parts aren't read as one.
    @Entry var carriesHeading = false
}
