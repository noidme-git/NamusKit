import NamusKitUITesting
import Testing

/// Where the kit's parts reach one another, read from its code as the "Used by" checks read it: for parts a drawing
/// can't show, such as a sheet's background, which shows only once the sheet is presented.
extension DocumentationTests {
    /// The voice search overlay drew on the system's sheet background in every theme, while the kit's other sheets
    /// take the theme's.
    @Test("Shown in a sheet, the voice search overlay is drawn on the theme's sheet surface, as the other sheets are")
    func voiceSearchSheetSurface() throws {
        #expect(try Self.uses().users(ofInternal: "sheetSurface").contains("VoiceSearchOverlay"))
    }

    /// Every template was drawn in the frame, so the skeleton's and the banners' lines named as their users the
    /// templates that always draw their content, which never show a placeholder or the offline bar.
    @Test("A template that always draws its content is drawn on the screen alone: it reaches no placeholder or banner")
    func alwaysLoadedReachNoPhase() throws {
        let uses = try Self.uses()
        #expect(uses.users["skeleton"]?.contains("ListTemplate") == true, "a template whose content loads does")
        for part in ["skeleton", "Banner", "bannerStyle", "bannerAnnounces"] {
            let reaching = (uses.users[part] ?? []).intersection(Self.alwaysLoaded)
            #expect(reaching.isEmpty, "\(part): \(reaching.sorted())")
        }
    }

    /// The templates that always draw their content: none has a phase.
    private static let alwaysLoaded: Set<String> = [
        "CallTemplate", "LockTemplate", "MediaSendTemplate", "OnboardingTemplate", "OutcomeTemplate",
        "PlacePickerTemplate", "ShareCodeTemplate", "SignInTemplate", "StepFlowTemplate"
    ]

    /// Which of the kit's components use which, read from its sources.
    private static func uses() throws -> ComponentUses {
        let components = Set(try components().map(\.name))
        return ComponentUses(files: try KitSources.files(withExtension: "swift"), components: components)
    }
}
