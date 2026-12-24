import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the pages' samples writes: through the template it fills, or the organism that is the whole page,
    /// such as the media viewer, in the state the gallery draws. A page adds entries of its own only for a control no
    /// component writes, such as the empty grid's Clear Filters or the requests' segments, which its own test checks;
    /// its shell writes the rest of "ui.page", and the shell isn't a sample (see ``drivePage(_:)``).
    static func pageDuty(of sample: PageSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .productGrid: .writes(.gridTemplate)
        case .productDetail: .writes(.detailTemplate)
        case .cart: .writes(.listTemplate)
        case .checkout: .writes(.stepFlowTemplate)
        case .outcome: .writes(.outcomeTemplate)
        case .profileDetail: .writes(.detailTemplate)
        case .discovery: .writes(.discoveryTemplate)
        case .requests: .writes(.listTemplate)
        case .profileEdit: .writes(.formTemplate)
        case .notifications: .writes(.listTemplate)
        case .conversation: .writes(.conversationTemplate)
        case .inbox: .writes(.listTemplate)
        case .call: .writes(.callTemplate)
        case .calls: .writes(.listTemplate)
        case .info: .writes(.infoTemplate)
        case .settings: .writes(.settingsTemplate)
        case .signIn: .writes(.signInTemplate)
        case .onboarding: .writes(.onboardingTemplate)
        case .search: .writes(.searchTemplate)
        case .lock: .writes(.lockTemplate)
        case .shareCode: .writes(.shareCodeTemplate)
        case .orderDetail: .writes(.detailTemplate)
        case .reviews: .writes(.listTemplate)
        case .matchList: .writes(.listTemplate)
        case .deleteAccount: .writes(.formTemplate)
        case .sellerChat: .writes(.conversationTemplate)
        case .matchChat: .writes(.conversationTemplate)
        case .chatMedia: .writes(.mediaViewer)
        case .mediaSend: .writes(.mediaSendTemplate)
        case .placePicker: .writes(.placePickerTemplate)
        case .history: .writes(.gridTemplate)
        case .returns: .writes(.stepFlowTemplate)
        case .productSearch: .writes(.searchTemplate)
        case .landing: .writes(.gridTemplate)
        case .home: .writes(.gridTemplate)
        case .wishlist: .writes(.gridTemplate)
        case .updates: .writes(.listTemplate)
        case .deals: .writes(.gridTemplate)
        case .store: .writes(.tabbedTemplate)
        }
    }

    /// Draws the pages' shell around a page of the app's words under `log`, switches its state, then its look, then
    /// an accessibility setting, which it never writes, and takes it away; returns what the shell writes, in order.
    static func drivePage(_ log: Log) -> [Written] {
        func shell(_ state: ProductGridState, _ settings: PageSettings, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                PageShell(.productGrid, state: .constant(state), settings: .constant(settings)) { _ in
                    Text(verbatim: appText)
                }
            }
            .frame(width: PhoneScreen.width, height: PhoneScreen.height)
            .log(log)
        }
        var settings = PageSettings()
        let stage = Stage(shell(.results, settings))
        stage.show(shell(.failed, settings))
        settings.family = .solid
        settings.colorScheme = .dark
        stage.show(shell(.failed, settings))
        settings.reducesTransparency = true
        stage.show(shell(.failed, settings))
        stage.show(shell(.failed, settings, isShown: false))
        return [
            Written(.notice, "appeared page=productGrid state=results family=glass appearance=light"),
            Written(.debug, "stateChanged state=failed"),
            Written(.debug, "themeChanged family=solid appearance=dark"),
            Written(.notice, "disappeared page=productGrid")
        ]
    }
}
