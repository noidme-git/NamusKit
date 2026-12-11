import Foundation
import NamusKitApp
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

/// The opener of links inside the app goes through NamusKitApp's route table, as a link the app opened itself, and
/// keeps no hold on the model.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RouteLinkOpenerTests {
    /// The sources of the routes opened.
    @MainActor
    final class Opened {
        var sources: [LinkSource] = []
    }

    func model(recording opened: Opened) -> AppModel {
        AppModel(
            modules: [],
            routes: [RouteHandler("help", path: "help") { route in opened.sources.append(route.source) }],
            linkOrigins: LinkOrigins(hosts: ["shop.example.com"]),
            clock: ManualClock()
        )
    }

    @Test func aLinkOpensItsRouteAsTheAppsOwnAndOneWithNoRouteIsRefused() async throws {
        let opened = Opened()
        let model = model(recording: opened)
        await model.start()
        let opener = RouteLinkOpener(model)
        #expect(await opener.open(try #require(URL(string: "https://shop.example.com/help"))))
        #expect(await opener.open(try #require(URL(string: "https://shop.example.com/nowhere"))) == false)
        #expect(opened.sources == [.app])
    }

    /// A model that hasn't started defers a link, so only a model that has gone makes the opener refuse one.
    @Test func itKeepsNoHoldOnTheModelAndOpensNothingOnceTheModelHasGone() async throws {
        let help = try #require(URL(string: "https://shop.example.com/help"))
        weak var gone: AppModel?
        let opener: RouteLinkOpener
        do {
            let model = model(recording: Opened())
            #expect(await RouteLinkOpener(model).open(help))
            gone = model
            opener = RouteLinkOpener(model)
        }
        #expect(gone == nil)
        #expect(await opener.open(help) == false)
    }
}
