import SwiftUI
@testable import NamusKitUI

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
             .liveStreamTemplate:
            .element(TemplateFrameLook.frame)
        case .sheetTemplate:
            // The sheet's chrome, not the frame: a container whose escape closes it.
            .element(SheetChromeLook.accessibility)
        }
    }
}
