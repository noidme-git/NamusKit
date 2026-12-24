import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    // swiftlint:disable cyclomatic_complexity function_body_length
    /// What VoiceOver gets from one of the form samples.
    static func formReading(of sample: FormSample) -> Reading {
        switch sample {
        case .phoneField, .phoneFieldInvalid:
            .control(
                name: PhoneFieldLook.codeAccessibility(SamplePhoneNumber.callingCode),
                target: ButtonChromeLook.labelAccessibility
            )
        case .phoneFieldFixedCode:
            // No code to tap: the code is read before the number's own name, at every stop on the field.
            .element(PhoneFieldLook.numberAccessibility(fixedCode: SamplePhoneNumber.callingCode))
        case .formField:
            formField("Name", isRequired: true)
        case .formFieldHelp:
            formField("Email")
        case .formFieldError:
            formField(
                "Email",
                error: ValidationMessage(String("Enter an email address like name@example.com"), reason: .format)
            )
        case .formFieldOverLimit:
            formField("Nickname")
        case .formFieldSecure:
            formField("Password")
        case .formFieldMultiline:
            formField("About me")
        case .cooldownButtonCooling:
            .control(
                name: CooldownButtonLook.accessibility(
                    phase: .cooling,
                    secondsLeft: Int(FormSampleView.wait),
                    locale: Locale(identifier: "en_IN")
                ),
                target: ButtonChromeLook.labelAccessibility
            )
        case .cooldownButtonReady:
            .control(
                name: CooldownButtonLook.accessibility(
                    phase: .ready,
                    secondsLeft: 0,
                    locale: Locale(identifier: "en_IN")
                ),
                target: ButtonChromeLook.labelAccessibility
            )
        case .reportForm:
            .element(ChoiceGroupLook.accessibility(title: Text(verbatim: "Why are you reporting this?")))
        case .deliveryCheck:
            .element(CheckedFieldLook.actionAccessibility(isChecking: false))
        case .deliveryCheckDeliverable:
            .element(DeliveryCheckLook.deliverToAccessibility("560001"))
        case .deliveryCheckUnavailable:
            .element(DeliveryCheckLook.deliverToAccessibility("744101"))
        case .addressForm, .addressFormErrors, .addressFormKitLabels, .reviewComposer:
            formPartsReading(of: sample)
        case .formFieldMenu:
            formFieldMenu(showing: "Select a reason", isRequired: true, error: "Choose a reason")
        case .formFieldMenuChosen:
            formFieldMenu(showing: "Arrived damaged")
        case .checkedField:
            // The field, then its button, which reads the app's title.
            .element(CheckedFieldLook.actionAccessibility(isChecking: false))
        case .formFieldMoney:
            valueField("Asking price", format: .currency(code: "INR"), isRequired: true)
        case .formFieldArea:
            valueField("Area", format: .area(.squareFeet, usage: .asProvided))
        case .formFieldYear:
            valueField("Year", format: .year)
        case .labelledInput:
            // The app's chips read as the field: its label, required.
            formField("Fuel", isRequired: true)
        case .labelledInputError:
            formField("Available from", error: FormSampleView.pastDay)
        }
    }
    // swiftlint:enable cyclomatic_complexity function_body_length

    /// A menu field labelled "Reason" showing `shown`: read by the label, "required" where it is, then what it shows,
    /// and the error as its hint.
    static func formFieldMenu(showing shown: String, isRequired: Bool = false, error: String? = nil) -> Reading {
        .element(FormFieldLook.menuAccessibility(
            label: Text(verbatim: "Reason"),
            isRequired: isRequired,
            shown: Text(verbatim: shown),
            error: error.map { ValidationMessage($0, reason: .missing) }
        ))
    }

    /// A value field labelled `label` in `format`: its input, read by the label and the unit the format writes beside
    /// the digits, in the locale the samples are drawn in, then "required" where it is.
    static func valueField(_ label: String, format: NumberFormat, isRequired: Bool = false) -> Reading {
        let unit = NumberEntry(format: format, fractionDigits: nil).affix(in: .current).map {
            Text(verbatim: $0.spokenName)
        }
        return .element(FormFieldLook.inputAccessibility(
            label: Text(verbatim: label),
            isRequired: isRequired,
            error: nil,
            unit: unit
        ))
    }

    /// A form field labelled `label`: its input, read by the label, "required" where it is, and the error as its hint.
    static func formField(_ label: String, isRequired: Bool = false, error: ValidationMessage? = nil) -> Reading {
        .element(FormFieldLook.inputAccessibility(label: Text(verbatim: label), isRequired: isRequired, error: error))
    }

    /// What VoiceOver gets from one of the common samples.
    static func commonReading(of sample: CommonSample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .footnote:
            .system("A footnote's words read themselves, as the system reads text")
        case .footnoteLearnMore:
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        case .featureRow, .featureRowPlain:
            .element(FeatureRowLook.accessibility)
        case .gatedContentLocked:
            .element(GatedContentLook.messageAccessibility(Text(verbatim: "Contact details show once she accepts")))
        case .gatedContentRequested:
            .element(GatedContentLook.messageAccessibility(Text(verbatim: "Photos show once Asha accepts")))
        case .gatedContentUnlocked:
            .element(GatedContentLook.accessibility)
        case .sponsoredMark:
            .control(
                name: IconButton(
                    title: Text(KitWords.whyThisAd),
                    otherNames: [Text(SponsoredMarkLook.explainShort)],
                    systemImage: SponsoredMarkLook.explainSymbol,
                    style: .borderless,
                    role: nil
                ) {}.accessibility,
                target: ButtonChromeLook.labelAccessibility
            )
        case .sponsoredMarkPlain:
            .element(CaptionLabelStyle.accessibility)
        case .bannerBar:
            .element(Banner<EmptyView>.accessibility)
        case .linkConfirmation:
            .addsNothing("It only decides what a tapped link does; the words and link read as the system reads them")
        case .notificationRow:
            .element(NotificationRowLook.unreadAccessibility)
        case .notificationRowRead:
            .element(NotificationRowLook.accessibility(canDelete: true))
        case .permissionPrompt, .permissionPromptDenied:
            .element(PermissionPromptLook.titleAccessibility)
        case .tipCard, .tipCardPlain:
            .element(TipCardStyle.Card.accessibility)
        case .generatedAnswerCard, .generatedAnswerCardGenerating:
            // A group of its parts, the disclosure first.
            .element(GeneratedAnswerCardLook.accessibility)
        }
    }
}

extension LogCoverageTests {
    /// What one of the form samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `FormSampleView`.
    static func formDuty(of sample: FormSample) -> Duty {
        switch sample {
        case .phoneField, .phoneFieldInvalid, .phoneFieldFixedCode:
            .writes(.phoneField)
        case .formField, .formFieldHelp, .formFieldError, .formFieldOverLimit, .formFieldSecure, .formFieldMultiline:
            .writes(.formField)
        case .cooldownButtonCooling, .cooldownButtonReady:
            .writes(.cooldownButton)
        case .reportForm:
            .writes(.reportForm)
        case .deliveryCheck, .deliveryCheckDeliverable, .deliveryCheckUnavailable:
            .writes(.deliveryCheck)
        case .addressForm, .addressFormErrors, .addressFormKitLabels:
            .writes(.addressForm)
        case .reviewComposer:
            .writes(.reviewComposer)
        case .formFieldMenu, .formFieldMenuChosen, .formFieldMoney, .formFieldArea, .formFieldYear, .labelledInput,
             .labelledInputError:
            .writes(.formField)
        case .checkedField:
            .writes(.checkedField)
        }
    }

    /// What one of the common samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `CommonSampleView`.
    static func commonDuty(of sample: CommonSample) -> Duty {
        switch sample {
        case .footnote, .footnoteLearnMore:
            .writes(.footnote)
        case .featureRow, .featureRowPlain:
            .silent(.featureRow)
        case .gatedContentLocked, .gatedContentRequested, .gatedContentUnlocked:
            .writes(.gatedContent)
        case .sponsoredMark, .sponsoredMarkPlain:
            .writes(.sponsoredMark)
        case .bannerBar:
            .writes(.banner)
        case .linkConfirmation:
            .writes(.linkConfirmation)
        case .notificationRow, .notificationRowRead:
            .writes(.notificationRow)
        case .permissionPrompt, .permissionPromptDenied:
            .writes(.permissionPrompt)
        case .tipCard, .tipCardPlain:
            .writes(.tip)
        case .generatedAnswerCard, .generatedAnswerCardGenerating:
            .writes(.generatedAnswerCard)
        }
    }
}
