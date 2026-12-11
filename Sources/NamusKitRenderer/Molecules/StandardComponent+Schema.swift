import NamusKitLanguage

extension StandardComponent {
    /// What the validator checks a node of the component against.
    var schema: ComponentSchema {
        typealias Property = ComponentSchema.Property
        switch self {
        case .vStack, .lazyVStack:
            return container([
                .constant("alignment", .named(Enumerations.horizontalAlignment.name)),
                .constant("spacing", .named(Enumerations.spacing.name))
            ])
        case .hStack:
            return container([
                .constant("alignment", .named(Enumerations.verticalAlignment.name)),
                .constant("spacing", .named(Enumerations.spacing.name))
            ])
        case .zStack:
            return container([.constant("alignment", .named(Enumerations.alignment.name))])
        case .lazyVGrid:
            return container([
                .constant("columns", .integer),
                .constant("spacing", .named(Enumerations.spacing.name))
            ])
        case .scrollView:
            return container([
                .constant("axis", .named(Enumerations.axis.name)),
                .constant("anchor", .named(Enumerations.scrollAnchor.name))
            ])
        case .list:
            return container([])
        case .section:
            return container([.value("header", .text), .value("footer", .text)])
        case .spacer, .separator:
            return ComponentSchema(type)
        case .sideBySide:
            return container([.constant("spacing", .named(Enumerations.spacing.name))])
        case .flowStack:
            return container([
                .constant("alignment", .named(Enumerations.horizontalAlignment.name)),
                .constant("spacing", .named(Enumerations.spacing.name))
            ])
        case .text:
            return ComponentSchema(
                type,
                properties: [
                    .value("text", .text, isRequired: true),
                    .constant("role", .named(Enumerations.textRole.name))
                ]
            )
        case .button:
            return ComponentSchema(
                type,
                properties: [
                    .value("title", .text, isRequired: true),
                    .constant("style", .named(Enumerations.buttonStyle.name)),
                    .constant("role", .named(Enumerations.buttonRole.name)),
                    .constant("tone", .named(Enumerations.tone.name))
                ],
                events: [.tap],
                acceptsChildren: true,
                accessibleName: .required(property: "title")
            )
        case .toggle:
            return ComponentSchema(
                type,
                properties: [
                    .value("title", .text, isRequired: true),
                    .binding("isOn", .bool, isRequired: true),
                    .constant("style", .named(Enumerations.toggleStyle.name))
                ],
                events: [.change],
                accessibleName: .required(property: "title")
            )
        case .stepper:
            return ComponentSchema(
                type,
                properties: [
                    .value("label", .text, isRequired: true),
                    .binding("value", .integer, isRequired: true),
                    .constant("minimum", .integer),
                    .value("maximum", .integer),
                    .constant("step", .integer)
                ],
                events: [.change],
                accessibleName: .required(property: "label")
            )
        case .textField:
            return ComponentSchema(
                type,
                properties: [
                    .binding("text", .string, isRequired: true),
                    .value("prompt", .text),
                    .constant("axis", .named(Enumerations.axis.name)),
                    .constant("lineLimit", .list(.integer))
                ],
                events: [.submit, .change],
                accessibleName: .required(property: nil)
            )
        case .picker:
            return ComponentSchema(
                type,
                properties: [
                    .value("title", .text, isRequired: true),
                    .binding("selection", .string, isRequired: true),
                    .constant("values", .list(.string), isRequired: true),
                    .constant("style", .named(Enumerations.pickerStyle.name))
                ],
                events: [.change],
                acceptsChildren: true,
                accessibleName: .required(property: "title")
            )
        case .progressView:
            return ComponentSchema(
                type,
                properties: [
                    .value("value", .optional(.number)),
                    .value("label", .text),
                    .constant("style", .named(Enumerations.progressStyle.name))
                ],
                events: [.appear]
            )
        case .gauge:
            return ComponentSchema(
                type,
                properties: [
                    .value("value", .number, isRequired: true),
                    .value("label", .text, isRequired: true),
                    .constant("minimum", .number),
                    .constant("maximum", .number),
                    .constant("style", .named(Enumerations.gaugeStyle.name)),
                    .constant("tone", .named(Enumerations.tone.name))
                ],
                accessibleName: .required(property: "label")
            )
        case .avatar:
            return ComponentSchema(
                type,
                properties: [
                    .value("name", .text, isRequired: true),
                    .value("colorSeed", .optional(.string)),
                    .constant("systemImage", .string),
                    .constant("size", .named(Enumerations.avatarSize.name))
                ]
            )
        case .badge:
            return ComponentSchema(
                type,
                properties: [
                    .value("count", .integer),
                    .constant("maximum", .integer),
                    .value("fraction", .optional(.number)),
                    .constant("tone", .named(Enumerations.tone.name))
                ]
            )
        case .chip:
            return ComponentSchema(
                type,
                properties: [
                    .value("title", .text, isRequired: true),
                    .constant("systemImage", .string),
                    .value("isSelected", .bool),
                    .constant("tone", .named(Enumerations.tone.name))
                ],
                events: [.tap]
            )
        case .icon:
            return ComponentSchema(
                type,
                properties: [
                    .constant("systemImage", .string, isRequired: true),
                    .value("name", .text),
                    .constant("coloring", .named(Enumerations.iconColoring.name))
                ],
                accessibleName: .required(property: "name")
            )
        case .iconButton:
            return ComponentSchema(
                type,
                properties: [
                    .value("title", .text, isRequired: true),
                    .constant("systemImage", .string, isRequired: true),
                    .constant("style", .named(Enumerations.iconButtonStyle.name)),
                    .constant("role", .named(Enumerations.buttonRole.name))
                ],
                events: [.tap],
                accessibleName: .required(property: "title")
            )
        case .priceText:
            return ComponentSchema(
                type,
                properties: [
                    .value("price", .money, isRequired: true),
                    .constant("emphasis", .named(Enumerations.priceEmphasis.name)),
                    .constant("zero", .named(Enumerations.priceZero.name))
                ]
            )
        case .originalPriceText:
            return ComponentSchema(
                type,
                properties: [.value("price", .money, isRequired: true), .value("caption", .text)]
            )
        case .stockStatusText:
            return ComponentSchema(
                type,
                properties: [
                    .value("status", .named(Enumerations.stockAvailability.name), isRequired: true),
                    .value("remaining", .optional(.integer))
                ]
            )
        case .timestampText:
            return ComponentSchema(
                type,
                properties: [
                    .value("date", .date, isRequired: true),
                    .constant("style", .named(Enumerations.timestampStyle.name))
                ]
            )
        case .durationText:
            return ComponentSchema(type, properties: [.value("duration", .duration, isRequired: true)])
        case .countText:
            return ComponentSchema(
                type,
                properties: [
                    .value("count", .integer, isRequired: true),
                    .constant("notation", .named(Enumerations.countNotation.name)),
                    .constant("isParenthesized", .bool)
                ]
            )
        case .ratingSymbol:
            return ComponentSchema(
                type,
                properties: [
                    .value("fill", .number, isRequired: true),
                    .constant("systemImage", .string),
                    .constant("tone", .named(Enumerations.tone.name))
                ]
            )
        case .deliveryMark:
            return ComponentSchema(
                type,
                properties: [
                    .value("status", .named(Enumerations.deliveryStatus.name), isRequired: true),
                    .constant("onMedia", .bool)
                ]
            )
        case .indicatorDot:
            return ComponentSchema(
                type,
                properties: [
                    .value("isActive", .bool),
                    .constant("tone", .named(Enumerations.tone.name)),
                    .constant("size", .named(Enumerations.indicatorSize.name))
                ]
            )
        case .verificationBadge:
            return ComponentSchema(
                type,
                properties: [
                    .constant("kind", .named(Enumerations.verificationKind.name), isRequired: true),
                    .constant("showsCaption", .bool)
                ],
                events: [ComponentSchema.Event("explain", isUserAction: true)]
            )
        case .imagePlaceholder:
            return ComponentSchema(
                type,
                properties: [
                    .constant("reason", .named(Enumerations.placeholderReason.name)),
                    .value("label", .text)
                ],
                accessibleName: .required(property: "label")
            )
        case .qrCodeImage:
            return ComponentSchema(
                type,
                properties: [.value("payload", .string, isRequired: true), .value("label", .text, isRequired: true)]
            )
        case .listRow:
            return ComponentSchema(
                type,
                properties: [.value("title", .text, isRequired: true), .value("subtitle", .text)],
                slots: [ComponentSchema.Slot("leading"), ComponentSchema.Slot("trailing")],
                events: [.tap]
            )
        case .banner:
            return ComponentSchema(
                type,
                properties: [
                    .value("title", .text, isRequired: true),
                    .value("message", .text),
                    .constant("systemImage", .string),
                    .constant("tone", .named(Enumerations.tone.name)),
                    .binding("isPresented", .bool)
                ],
                slots: [ComponentSchema.Slot("actions")]
            )
        case .emptyState:
            return ComponentSchema(
                type,
                properties: [
                    .value("title", .text, isRequired: true),
                    .constant("systemImage", .string, isRequired: true),
                    .value("description", .text)
                ],
                slots: [ComponentSchema.Slot("actions")]
            )
        }
    }

    /// A container's schema: `properties`, and children.
    private func container(_ properties: [ComponentSchema.Property]) -> ComponentSchema {
        ComponentSchema(type, properties: properties, acceptsChildren: true)
    }
}
