import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The bars a template's screen pins: they keep what they are while the content changes what it draws.
extension TemplateFrameTests {
    @Test("A screen's bars stay while its content switches what it draws, as a frame's phases do: a banner shows once")
    func barsOutliveTheContent() {
        let sink = InMemoryLogSink()
        func screen(showsRows: Bool) -> some View {
            TemplateScreen(ListTemplateEvents.self) { _ in
                if showsRows {
                    Text(verbatim: LogCoverageTests.appText)
                } else {
                    Color.clear
                }
            } bars: {
                Banner(Text(verbatim: LogCoverageTests.appText))
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .notice))
        }
        let stage = Stage(screen(showsRows: false))
        stage.show(screen(showsRows: true))
        stage.show(screen(showsRows: false))
        let banner = sink.entries.filter { $0.category == BannerEvents.category }.map(\.message)
        #expect(banner.count == 1, "the banner was drawn anew")
        #expect(banner.first?.hasPrefix("appeared") == true)
    }
}
