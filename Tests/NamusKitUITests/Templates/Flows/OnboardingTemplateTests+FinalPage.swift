import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The onboarding template's final page: counted by what it draws, so one left out behind an `if` that's false
/// isn't a page, and one made of several views is one.
extension OnboardingTemplateTests {
    @Test("A final page that's an `if` that's false isn't a page: the app's last page is, and Continue there completes")
    func finalPageLeftOut() throws {
        let host = OnboardingHostState()
        host.page.value = 1
        func onboarding(asksForNotifications: Bool) -> some View {
            OnboardingTemplate(page: host.page.binding) {
                Text(verbatim: "Welcome")
                Text(verbatim: "Calls")
            } finalPage: { _ in
                if asksForNotifications {
                    Text(verbatim: "Notifications")
                }
            } bar: { pager in
                host.keep(pager)
            } complete: {
                host.completions += 1
            }
            .frame(width: 390, height: 640)
        }
        let applied = AppliedAccessibilityReading.values(in: onboarding(asksForNotifications: false))
        #expect(applied.contains(PageIndicatorLook.accessibility(page: 1, count: 2)), "Page 2 of 2")
        #expect(
            applied.filter { $0 == OnboardingTemplateLook.page(isCurrent: false) }.count == 1,
            "beside the page that shows, only the app's first page: no final page"
        )
        _ = Stage(onboarding(asksForNotifications: false))
        let pager = try #require(host.proxy)
        #expect(pager.count == 2)
        #expect(pager.isLast)
        pager.next()
        #expect(host.completions == 1)
        #expect(host.page.value == 1)
    }

    @Test("A final page made of several views is one page: the indicator, the proxy and VoiceOver count it once")
    func finalPageOfSeveralViews() throws {
        let host = OnboardingHostState()
        func onboarding() -> some View {
            OnboardingTemplate(page: host.page.binding) {
                Text(verbatim: "Welcome")
                Text(verbatim: "Calls")
            } finalPage: { _ in
                Image(systemName: "bell")
                Text(verbatim: "Turn on notifications")
                Text(verbatim: "Allow")
            } bar: { pager in
                host.keep(pager)
            } complete: {
                host.completions += 1
            }
            .frame(width: 390, height: 640)
        }
        let applied = AppliedAccessibilityReading.values(in: onboarding())
        #expect(applied.contains(PageIndicatorLook.accessibility(page: 0, count: 3)), "Page 1 of 3")
        #expect(
            applied.filter { $0 == OnboardingTemplateLook.page(isCurrent: false) }.count == 2,
            "beside the page that shows: the app's second page and the final page, as one"
        )
        _ = Stage(onboarding())
        #expect(try #require(host.proxy).count == 3)
    }
}
