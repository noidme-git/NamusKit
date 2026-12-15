extension Vocabulary {
    /// The vocabulary every conformance vector is built against (spec 12.3), the shop example included. It adds the
    /// role `tile` to `SurfaceRole`, and the permission `calendar` to `Permission`, which its one capability,
    /// `calendar.add`, asks for; IR 0.1 carries neither. It registers no data provider, no native screen and no
    /// record type.
    ///
    /// `namus check` uses it until the tool reads a host's vocabulary file.
    public static let conformance = Vocabulary(
        atoms: [
            Atom("AvailabilityText", unlabelled: Parameter("status", .enumeration("Availability"), isRequired: true)),
            Atom("Badge", labelled: [Parameter("count", .integer), Parameter("fraction", .number)]),
            Atom("Banner", unlabelled: Parameter("title", .text, isRequired: true), labelled: [
                Parameter("message", .text),
                Parameter("systemImage", .string, input: .constant),
                Parameter("tone", .enumeration("Tone")),
                Parameter("isPresented", .bool, input: .binding)
            ]),
            Atom("Button", unlabelled: Parameter("title", .text, isRequired: true),
                 labelled: [Parameter("style", .enumeration("ButtonStyle"))],
                 events: [Event("tap", isPersonsAction: true)]),
            Atom("EmptyState", unlabelled: Parameter("title", .text, isRequired: true), labelled: [
                Parameter("systemImage", .string, input: .constant),
                Parameter("description", .text)
            ], slots: ["actions"]),
            Atom("HStack", labelled: [
                Parameter("alignment", .enumeration("VerticalAlignment")),
                Parameter("spacing", .builtInEnumeration(.spacing))
            ], takesChildren: true),
            Atom("Icon", labelled: [
                Parameter("systemImage", .string, input: .constant, isRequired: true),
                Parameter("name", .text, isRequired: true)
            ], accessibleName: .needed(fromProperty: "name")),
            Atom("List", takesChildren: true),
            Atom("ListRow", unlabelled: Parameter("title", .text, isRequired: true), slots: ["trailing"],
                 events: [Event("tap", isPersonsAction: true)]),
            Atom("OriginalPriceText", unlabelled: Parameter("price", .money, isRequired: true),
                 labelled: [Parameter("caption", .text)]),
            Atom("PriceText", unlabelled: Parameter("price", .money, isRequired: true),
                 labelled: [Parameter("emphasis", .enumeration("Emphasis"))]),
            Atom("ProductImage", unlabelled: Parameter("image", .image, isRequired: true)),
            Atom("ProgressView"),
            Atom("RatingSymbol", labelled: [Parameter("fill", .number, isRequired: true)],
                 accessibleName: .needed(fromProperty: nil)),
            Atom("ScrollView", takesChildren: true),
            Atom("Stepper", unlabelled: Parameter("label", .text, isRequired: true), labelled: [
                Parameter("value", .integer, input: .binding, isRequired: true),
                Parameter("minimum", .integer),
                Parameter("maximum", .integer)
            ]),
            Atom("Text", unlabelled: Parameter("text", .text, isRequired: true),
                 labelled: [Parameter("role", .enumeration("TextRole"))]),
            Atom("VStack", labelled: [
                Parameter("alignment", .enumeration("HorizontalAlignment")),
                Parameter("spacing", .builtInEnumeration(.spacing))
            ], takesChildren: true)
        ],
        enumerations: [
            Enumeration("Availability", cases: ["inStock", "lowStock", "outOfStock"]),
            Enumeration("ButtonStyle", cases: ["primary", "secondary"]),
            Enumeration("Emphasis", cases: ["regular", "prominent"]),
            Enumeration("HorizontalAlignment", cases: ["leading", "center", "trailing"]),
            Enumeration("TextRole", cases: ["title", "headline", "body", "secondary", "caption"]),
            Enumeration("Tone", cases: ["info", "success", "warning", "danger"]),
            Enumeration("VerticalAlignment", cases: ["top", "center", "bottom", "firstTextBaseline"])
        ],
        capabilities: [
            Capability("calendar.add", parameters: [
                Parameter("title", .string, isSensitive: true),
                Parameter("start", .date)
            ], needsPersonsAction: true, permission: "calendar")
        ],
        surfaceRoles: ["tile"]
    )
}
