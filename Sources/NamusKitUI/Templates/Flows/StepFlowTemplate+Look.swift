import NamusKitCore
import SwiftUI

/// A step flow's rules for a try the step didn't let through, and its words: its Back is the shared steps'
/// (`TemplateStepsLook`).
enum StepFlowTemplateLook {
    /// A try to go on from `step` that the step didn't let through. It writes the try, with how many fields are in
    /// error where there are any. With some, it counts the try in `tries`, which shows the summary, and gives the
    /// first field in error to take people to: nil under VoiceOver, as `isVoiceOverOn` says, which moves to the
    /// summary instead.
    static func refuse<Field: Hashable>(
        step: Int,
        problems: [FormProblem<Field>],
        tries: inout TemplateProblemTries,
        isVoiceOverOn: Bool,
        events: StepFlowTemplateEvents
    ) -> Field? {
        let fieldCount = TemplateProblemsLook.fieldCount(of: problems)
        events.stepBlocked(step, fieldCount: fieldCount)
        guard fieldCount > 0 else { return nil }
        tries.refuse()
        return isVoiceOverOn ? nil : TemplateProblemsLook.firstField(of: problems)
    }

    /// "Summary": the label of the summary's disclosure where the app gives none.
    static var summaryWords: LocalizedStringResource {
        LocalizedStringResource(
            "step-flow-template.summary",
            defaultValue: "Summary",
            bundle: #bundle,
            comment: """
                The label of a section people open to see what a task done in steps comes to, such as an order's \
                lines and total during checkout.
                """
        )
    }
}

/// What a step flow template writes to the log, under "ui.step-flow-template": the entries every template writes, each
/// move from one step to another, and each try to go on from a step that doesn't let people, with how many fields are
/// in error where there are any, steps numbered from 1.
struct StepFlowTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.step-flow-template"

    let log: Log

    /// Events written to `log`, under the step flow template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The task moved from step `previous` to step `current`, both from 0.
    func navigated(from previous: Int, to current: Int) {
        log.notice("navigated from=\(max(previous, 0) + 1) to=\(max(current, 0) + 1)")
    }

    /// People tried to go on from `step`, from 0, which doesn't let them yet, with `fieldCount` fields in error: none
    /// by default, which leaves the count out.
    func stepBlocked(_ step: Int, fieldCount: Int = 0) {
        if fieldCount > 0 {
            log.warning("stepBlocked step=\(max(step, 0) + 1) fieldCount=\(fieldCount)")
        } else {
            log.warning("stepBlocked step=\(max(step, 0) + 1)")
        }
    }
}
