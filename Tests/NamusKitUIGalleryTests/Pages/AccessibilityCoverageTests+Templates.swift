import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the template samples: the frame, a container of the parts the app gave it,
    /// each read as it is; the offline bar, the placeholders and the empty content read as their own components do.
    static func templateReading(of sample: TemplateSample) -> Reading {
        switch sample {
        case .listTemplate, .listTemplateLoading, .listTemplateOffline, .listTemplateEmpty, .gridTemplate,
             .gridTemplateLoading, .detailTemplate, .stepFlowTemplate, .infoTemplate, .settingsTemplate, .formTemplate,
             .searchTemplate, .searchTemplateIdle, .outcomeTemplate, .signInTemplate, .callTemplate,
             .discoveryTemplate, .conversationTemplate, .onboardingTemplate, .lockTemplate, .shareCodeTemplate,
             .mediaSendTemplate, .placePickerTemplate, .categoryBrowserTemplate, .cameraTemplate,
             .liveStreamTemplate, .tabbedTemplate, .pagedFeedTemplate:
            .element(TemplateFrameLook.frame)
        case .liveProgressTemplate:
            // A Live Activity's view, not a screen: its steps read as their bar does.
            .element(StepProgressLook.accessibility)
        case .sheetTemplate:
            // The sheet's chrome, not the frame: a container whose escape closes it.
            .element(SheetChromeLook.accessibility)
        case .gridTemplateModules:
            // The frame, then each module a group of its own; the row across the grid and the end row read as drawn.
            .element(GridTemplateLook.moduleAccessibility)
        case .gridTemplatePageFailed:
            // After the cards, Try Again in the progress indicator's place, which asks again.
            .element(TemplatePagerLook.retryAccessibility)
        }
    }
}
