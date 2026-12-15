import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    // swiftlint:disable cyclomatic_complexity
    /// What one of the template samples writes: one case for each template, which a lookup would hide.
    static func templateDuty(of sample: TemplateSample) -> Duty {
        switch sample {
        case .listTemplate, .listTemplateLoading, .listTemplateOffline, .listTemplateEmpty: .writes(.listTemplate)
        case .gridTemplate, .gridTemplateLoading: .writes(.gridTemplate)
        case .detailTemplate: .writes(.detailTemplate)
        case .stepFlowTemplate: .writes(.stepFlowTemplate)
        case .infoTemplate: .writes(.infoTemplate)
        case .settingsTemplate: .writes(.settingsTemplate)
        case .formTemplate: .writes(.formTemplate)
        case .searchTemplate, .searchTemplateIdle: .writes(.searchTemplate)
        case .outcomeTemplate: .writes(.outcomeTemplate)
        case .signInTemplate: .writes(.signInTemplate)
        case .callTemplate: .writes(.callTemplate)
        case .discoveryTemplate: .writes(.discoveryTemplate)
        }
    }
    // swiftlint:enable cyclomatic_complexity

    // MARK: - Driving the templates, as ``drive(_:into:)`` asks

    /// Draws a ``ListTemplate`` loading, then with three rows and five, then failed, then gone; then pulls it and asks
    /// it for more through the seams its views call.
    static func driveListTemplate(_ log: Log) -> [Written] {
        func list(_ phase: ContentPhase, rows: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                ListTemplate(phase: phase) {
                    ForEach(0..<rows, id: \.self) { row in
                        Text(verbatim: "\(appText) \(row)")
                    }
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(list(.loading, rows: 0))
        stage.show(list(.loaded, rows: 3))
        stage.show(list(.loaded, rows: 5))
        stage.show(list(.failed, rows: 5))
        stage.show(list(.failed, rows: 5, isShown: false))
        let events = ListTemplateEvents(log: log)
        events.refreshPulled()
        var paging = TemplatePaging()
        if let request = paging.request(at: 5) {
            events.loadMoreRequested(request: request)
        }
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.debug, "rowCount count=3"),
            Written(.debug, "rowCount count=5"),
            Written(.notice, "phaseChanged phase=failed"),
            Written(.warning, "failedShown"),
            Written(.notice, "disappeared"),
            Written(.info, "refreshPulled"),
            Written(.debug, "loadMoreRequested request=1")
        ]
    }

    /// Draws a ``GridTemplate`` a phone's width, then a tablet's, then offline, then gone.
    static func driveGridTemplate(_ log: Log) -> [Written] {
        func grid(width: CGFloat, phase: ContentPhase = .loaded, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                GridTemplate(phase: phase) {
                    ForEach(0..<4, id: \.self) { card in
                        Text(verbatim: "\(appText) \(card)")
                    }
                }
                .frame(width: width, height: 640)
            }
            .log(log)
        }
        let stage = Stage(grid(width: 390))
        stage.show(grid(width: 820))
        stage.show(grid(width: 820, phase: .offline(lastUpdated: nil)))
        stage.show(grid(width: 820, isShown: false))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.debug, "columns count=2"),
            Written(.debug, "columns count=4"),
            Written(.notice, "phaseChanged phase=offline"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``DetailTemplate`` loading, then loaded, which brings its one section into view, then gone; then
    /// pulls it.
    static func driveDetailTemplate(_ log: Log) -> [Written] {
        func detail(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                DetailTemplate(phase: phase) {
                    Section {
                        Text(verbatim: appText)
                    } header: {
                        Text(verbatim: appText)
                    }
                } header: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(detail(.loading))
        stage.show(detail(.loaded))
        stage.show(detail(.loaded, isShown: false))
        DetailTemplateEvents(log: log).refreshPulled()
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.notice, "sectionVisible index=0"),
            Written(.notice, "disappeared"),
            Written(.info, "refreshPulled")
        ]
    }

    /// Draws a ``StepFlowTemplate`` on its first step, then its second, then its first again, then gone; then tries
    /// to go on from a step that doesn't let it, through the seam its bar's proxy calls.
    static func driveStepFlowTemplate(_ log: Log) -> [Written] {
        func flow(step: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                StepFlowTemplate(step: .constant(step), count: 3) {
                    Text(verbatim: appText)
                } summary: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(flow(step: 0))
        stage.show(flow(step: 1))
        stage.show(flow(step: 0))
        stage.show(flow(step: 0, isShown: false))
        StepFlowTemplateEvents(log: log).stepBlocked(1)
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "navigated from=1 to=2"),
            Written(.notice, "navigated from=2 to=1"),
            Written(.notice, "disappeared"),
            Written(.warning, "stepBlocked step=2")
        ]
    }

    /// Draws an ``InfoTemplate`` loading, then loaded, which brings its one section into view, then gone; then pulls
    /// it.
    static func driveInfoTemplate(_ log: Log) -> [Written] {
        func info(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                InfoTemplate(appText, subtitle: Text(verbatim: appText), phase: phase) {
                    Section {
                        Text(verbatim: appText)
                    } header: {
                        Text(verbatim: appText)
                    }
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(info(.loading))
        stage.show(info(.loaded))
        stage.show(info(.loaded, isShown: false))
        InfoTemplateEvents(log: log).refreshPulled()
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.notice, "sectionVisible index=0"),
            Written(.notice, "disappeared"),
            Written(.info, "refreshPulled")
        ]
    }

    /// Draws a ``SettingsTemplate`` with its three rows, then searched down to one, then gone; then taps a row through
    /// the seam its rows' buttons call.
    static func driveSettingsTemplate(_ log: Log) -> [Written] {
        func settings(query: String, rows: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                SettingsTemplate(searchText: .constant(query)) {
                    Section {
                        ForEach(0..<rows, id: \.self) { row in
                            Text(verbatim: "\(appText) \(row)")
                        }
                    } header: {
                        Text(verbatim: appText)
                    }
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(settings(query: "", rows: 3))
        stage.show(settings(query: appText, rows: 1))
        stage.show(settings(query: appText, rows: 1, isShown: false))
        SettingsTemplateEvents(log: log).rowTapped(TemplateRowPosition(section: 0, index: 2))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.debug, "searched resultCount=1"),
            Written(.notice, "disappeared"),
            Written(.info, "rowTapped section=0 index=2")
        ]
    }

    /// Draws a ``FormTemplate`` with two fields in error and saves through its bar's proxy, then hides it; then ends a
    /// save each way and answers leaving each way, through the seams its views call.
    static func driveFormTemplate(_ log: Log) -> [Written] {
        let kept = KeptFormProxy()
        func form(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                FormHost(problems: [.name, .phone], kept: kept)
                    .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(form())
        kept.proxy?.save()
        stage.show(form(isShown: false))
        let events = FormTemplateEvents(log: log)
        events.saved()
        events.saveFailed(FormSaveFailure.offline)
        FormTemplateLook.answer(discards: false, events: events) {}
        FormTemplateLook.answer(discards: true, events: events) {}
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.info, "saveTapped"),
            Written(.warning, "validationFailed fieldCount=2"),
            Written(.notice, "disappeared"),
            Written(.info, "saved"),
            Written(.error, "saveFailed error=FormSaveFailure.offline"),
            Written(.info, "discardCancelled"),
            Written(.info, "discardConfirmed")
        ]
    }

    /// Draws a ``SearchTemplate`` with nothing typed, then with results, then finding nothing, then gone; then
    /// chooses a scope and opens a result through the seams its scope bar and rows call.
    static func driveSearchTemplate(_ log: Log) -> [Written] {
        func search(_ query: String, _ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                SearchTemplate(text: .constant(query), phase: phase) {
                    Section {
                        Text(verbatim: appText)
                    } header: {
                        Text(verbatim: appText)
                    }
                } suggestions: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(search("", .loaded))
        stage.show(search(appText, .loaded))
        stage.show(search(appText, .empty))
        stage.show(search(appText, .empty, isShown: false))
        let events = SearchTemplateEvents(log: log)
        events.scopeChosen(index: 1)
        events.resultOpened(TemplateRowPosition(section: 0, index: 1))
        // The search's first step is written as it's first drawn, before the frame writes that it appeared.
        return [
            Written(.debug, "searchPhase phase=idle"),
            Written(.notice, "appeared phase=loaded"),
            Written(.debug, "searchPhase phase=results"),
            Written(.notice, "phaseChanged phase=empty"),
            Written(.debug, "searchPhase phase=noResults"),
            Written(.notice, "disappeared"),
            Written(.info, "scopeChosen index=1"),
            Written(.info, "resultOpened section=0 index=1")
        ]
    }

    /// Draws an ``OutcomeTemplate`` pending, then settled, then gone; then refreshes it through the seam its wait
    /// calls.
    static func driveOutcomeTemplate(_ log: Log) -> [Written] {
        func outcome(_ status: OutcomeStatus, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                OutcomeTemplate(appText, status: status, detail: Text(verbatim: appText)) {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(outcome(.pending))
        stage.show(outcome(.success))
        stage.show(outcome(.success, isShown: false))
        OutcomeTemplateEvents(log: log).refreshed(.success)
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "outcome status=pending"),
            Written(.notice, "outcome status=success"),
            Written(.notice, "disappeared"),
            Written(.debug, "refreshed status=success")
        ]
    }

    /// Draws a ``SignInTemplate`` on its identifier, then its code, then gone; then submits without consent, and ends
    /// a submit refused and one failed, through the seams its bar and its submit call.
    static func driveSignInTemplate(_ log: Log) -> [Written] {
        func signIn(_ step: SignInStep, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                SignInTemplate(step: .constant(step)) { _ in
                    Text(verbatim: appText)
                } code: { _ in
                    Text(verbatim: appText)
                } submit: { _ in }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(signIn(.identifier))
        stage.show(signIn(.code))
        stage.show(signIn(.code, isShown: false))
        let events = SignInTemplateEvents(log: log)
        _ = SignInTemplateLook.start(.identifier, hasConsent: false, isSubmitting: false, events: events)
        events.rejected(.code, reason: .wrongCode)
        events.failed(.code, SignInTestFailure.offline)
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "step step=identifier"),
            Written(.notice, "step step=code"),
            Written(.notice, "disappeared"),
            Written(.info, "submitted step=identifier"),
            Written(.warning, "rejected step=identifier reason=consentMissing"),
            Written(.warning, "rejected step=code reason=wrongCode"),
            Written(.error, "failed step=code error=SignInTestFailure.offline")
        ]
    }

    /// Draws a ``CallTemplate`` ringing out, then connected, then made small and full again, then gone.
    static func driveCallTemplate(_ log: Log) -> [Written] {
        func call(_ phase: CallPhase, isMinimized: Bool = false, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                CallTemplate(phase: phase, isMinimized: .constant(isMinimized)) {
                    Text(verbatim: appText)
                } header: {
                    Text(verbatim: appText)
                } minimizedTile: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 844)
            }
            .log(log)
        }
        let stage = Stage(call(.outgoing))
        stage.show(call(.connected))
        stage.show(call(.connected, isMinimized: true))
        stage.show(call(.connected))
        stage.show(call(.connected, isShown: false))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "callPhase phase=outgoing"),
            Written(.notice, "callPhase phase=connected"),
            Written(.notice, "minimized"),
            Written(.notice, "disappeared"),
            Written(.notice, "restored"),
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``DiscoveryTemplate`` loading, then with its cards, then with none left, then gone.
    static func driveDiscoveryTemplate(_ log: Log) -> [Written] {
        func discovery(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                DiscoveryTemplate(phase: phase) {
                    Text(verbatim: appText)
                } header: {
                    Text(verbatim: appText)
                } empty: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 844)
            }
            .log(log)
        }
        let stage = Stage(discovery(.loading))
        stage.show(discovery(.loaded))
        stage.show(discovery(.empty))
        stage.show(discovery(.empty, isShown: false))
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.notice, "phaseChanged phase=empty"),
            Written(.notice, "stackEmptied"),
            Written(.notice, "disappeared")
        ]
    }
}
