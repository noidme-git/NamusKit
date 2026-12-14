/// What a node of a syntax tree is: one production of the syntactic grammar (spec chapter 5), or a run of tokens
/// the parser skipped after a syntax error.
///
/// A node is named for its production. A few productions that only choose between others (`Value`,
/// `ArgumentValue`, `PropertyValue`, `TypeExpression`, `ElseBranch`, `Literal`) and single words (`Level`, `Region`,
/// `Mark`, `CaseName`, `ForNames`) have no node of their own: their tokens and nodes stand in the node that holds
/// them. A brace-delimited list that the grammar writes inline, such as a record's fields, gets a node of its own,
/// so every list of lines is one node.
public enum SyntaxKind: Hashable, Sendable, CaseIterable {
    // MARK: Files (5.2)

    /// A whole file: its imports and declarations, then the end of the file.
    case file
    /// `import` a name and a path, ending its line.
    case importDeclaration

    // MARK: Declarations (5.3)

    /// `screen`, a type name, parameters and a member block.
    case screenDeclaration
    /// `molecule`, `organism` or `template`, a type name, type parameters, parameters and a member block.
    case componentDeclaration
    /// `model`, a type name and a member block.
    case modelDeclaration
    /// `type`, a type name, type parameters and a ``fieldBlock``.
    case recordDeclaration
    /// `enum`, a type name, type parameters and a ``caseBlock``.
    case enumDeclaration
    /// `func`, a name, type parameters, parameters, `->`, a ``typeSpec`` and a ``functionBlock``.
    case functionDeclaration
    /// `prompt`, a name, parameters, `->`, a ``typeSpec`` and a member block.
    case promptDeclaration
    /// `endpoint`, a name, parameters, `->`, a ``typeSpec`` and a ``propertyBlock``.
    case endpointDeclaration
    /// `app`, a type name and a member block.
    case appDeclaration
    /// `package`, a string and a member block.
    case packageDeclaration
    /// `test`, a string and a block of test steps.
    case testDeclaration
    /// The braces of a record and its fields, one on each line.
    case fieldBlock
    /// A name, `:` and a ``typeSpec``: a field of a record or of an enumeration case's payload.
    case field
    /// The braces of an enumeration and its cases, one on each line.
    case caseBlock
    /// `case`, a name, and the ``payloadFields`` it may carry.
    case enumCase
    /// The parentheses of an enumeration case's payload and its fields.
    case payloadFields
    /// The braces of a function and its items, one on each line.
    case functionBlock

    // MARK: Members (5.4)

    /// The braces of a declaration and its members, one on each line.
    case memberBlock
    /// A name, `:` and a value: a property of a declaration, an alert, an entry or an endpoint.
    case property
    /// The braces of an entry or an endpoint and its properties, one on each line.
    case propertyBlock
    /// `persist`, `state`, a name, `:`, a ``typeSpec``, `=` and an initial value.
    case stateMember
    /// `derived`, a name, `:`, a ``typeSpec``, `=` and an expression.
    case derivedMember
    /// `source`, a name, `:`, a ``typeSpec``, `=` and an expression.
    case sourceMember
    /// `event`, a name and parameters.
    case eventMember
    /// `action`, a name, parameters and a block.
    case actionMember
    /// `on`, an event's name, the names of its payload values, and a block.
    case onHandler
    /// The parentheses of the payload names of an `on` handler or a slot fill.
    case payloadNames
    /// `alert`, a name and an ``alertBlock``.
    case alertMember
    /// The braces of an alert and its properties and buttons, one on each line.
    case alertBlock
    /// `button`, a string, a role, and a block.
    case alertButton
    /// `body`, `toolbar` or `bottom`, and a block of views.
    case regionMember
    /// `preview`, a string and a block of views.
    case previewMember
    /// A manifest's entry: a word, a name or a string, and a ``propertyBlock``.
    case entry

    // MARK: Parameters and types (5.5)

    /// The parentheses of a declaration's, an event's or a slot's parameters.
    case parameters
    /// A name, `:`, a ``typeSpec`` and a default value.
    case parameter
    /// `slot`, a name, its parameters, and `?` for an optional slot.
    case slotParameter
    /// `<`, type parameters and `>`.
    case typeParameters
    /// A type name and the constraint it may carry.
    case typeParameter
    /// A type, a refinement and a mark: `integer in 1...20 plain`.
    case typeSpec
    /// `binding` and a type.
    case bindingType
    /// The types of a function's parameters in parentheses, `->` and the type of its result.
    case functionType
    /// A named type: its qualifiers, its word, its type arguments and `?` for an optional type.
    case type
    /// `<`, types and `>`.
    case typeArguments
    /// `in` and a range, or `max` and a count.
    case refinement
    /// A number with an optional `-`, in a refinement.
    case signedNumber

    // MARK: Views (5.6)

    /// A component call in a view: a callee, arguments, a block and modifiers.
    case viewCall
    /// A view call's names: qualifiers joined by `.`, then a type name.
    case callee
    /// The braces of a view call and its items, one on each line.
    case callBlock
    /// `slot`, a name, payload names and a block of views.
    case slotFill
    /// A slot's name and its arguments: where a component draws what its caller gave.
    case slotPlacement
    /// A line end, `.`, a name and arguments, after a view call.
    case modifier

    // MARK: Actions, functions and control flow (5.7, 5.8)

    /// The braces of a block of statements, one on each line.
    case block
    /// `let`, a name, a type, `=` and a value.
    case letStatement
    /// `try`, `?`, `await` and a call: an effect, which stands alone.
    case effectCall
    /// An expression, and `=` and a value when it assigns.
    case expressionStatement
    /// `do`, a block, `catch`, a name, a block, and `finally` and a block.
    case doStatement
    /// `return`, and the value a function returns.
    case returnStatement
    /// `if`, a condition, a block, and `else` with another `if` or a block.
    case ifStatement
    /// `for`, one or two names, `in`, a list, `key` and an expression in a view, and a block.
    case forStatement
    /// `match`, an expression and an ``armBlock``.
    case matchStatement
    /// The braces of a `match` and its arms, one on each line.
    case armBlock
    /// `case`, patterns, `=>` and an ``armBody``.
    case matchArm
    /// `.`, a case name and payload names, or `_`.
    case pattern
    /// The parentheses of the names a pattern gives to payload values.
    case patternNames
    /// An arm's statements, or `{}`.
    case armBody

    // MARK: Expressions (5.9)

    /// A condition, `?`, a value, `:` and another value.
    case conditionalExpression
    /// Two operands and an operator between them.
    case binaryExpression
    /// `!` or `-`, and an operand.
    case prefixExpression
    /// An expression, `.` and a name.
    case memberExpression
    /// An expression, and `[`, an index and `]`.
    case indexExpression
    /// An expression and ``arguments``.
    case callExpression
    /// An expression, `.`, `with` and ``arguments``: a copy of a record with some fields replaced.
    case recordUpdateExpression
    /// `(`, an expression and `)`.
    case parenthesizedExpression
    /// A number, a duration, a string, `true`, `false` or `null`.
    case literalExpression
    /// A name or a type name.
    case nameExpression
    /// `.`, a case name and arguments: a case of the enumeration the context expects.
    case implicitMemberExpression
    /// `[`, elements and `]`.
    case listLiteral
    /// `[`, entries and `]`, or `[:]`.
    case mapLiteral
    /// A key, `:` and a value, in a map literal.
    case mapEntry
    /// The parentheses of a call and its arguments.
    case arguments
    /// A label, `:` and a value.
    case argument
    /// Names, `=>` and an expression.
    case lambda
    /// `$` and names joined by `.`: a state the callee may write.
    case bindingReference

    // MARK: Clauses, prompts, generated code and tests (5.10)

    /// `uses`, `may`, `must`, `never`, `needs` or `limits`, and its list.
    case clause
    /// The name of something a body may use: qualifiers joined by `.`, then a name or a type name.
    case useName
    /// Names joined by `.`.
    case qualifiedName
    /// `example`, a string and an ``exampleBlock``.
    case example
    /// The braces of an example and its `given` and `expect` lines.
    case exampleBlock
    /// `given` and its arguments.
    case givenLine
    /// A name, `:` and a value, in a `given` line.
    case givenArgument
    /// `expect` and its phrases.
    case expectation
    /// A check word and its operands, or a test step.
    case phrase
    /// `says` and the text a body is drafted from.
    case says
    /// `instructions` or `asks`, and the text of a run-time prompt.
    case promptText
    /// `gen`, a hash and the block a tool drafted.
    case genRegion

    // MARK: Recovery

    /// Tokens the parser skipped after a syntax error, up to where it could read on.
    case error
}
