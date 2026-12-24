import SwiftParser
import SwiftSyntax

/// What begins or ends a quoted text, or escapes in it, for a shell, a database or another reader of bytes.
private let quotes = "'\"\\`".unicodeScalars

/// A `'` with a combining mark after it is one Character with the mark, and no `"'"`, so a quote that is looked for among
/// Characters is not found there, and stays as it was in a text that is to be quoted.
///
/// The mend splits the scalars and joins what stands between. With Swift 6.4.3 on Linux, built by `swiftc -O`, on 4 MB
/// with a `'` in each 20 bytes, it took 0.04 s, and String's `replacing` 0.05 s. The scalars' own `replacing`, which is
/// shorter, took 1.7 s on 0.64 MB and 8.4 s on 1.28 MB, as its time grows with the square of the count of quotes.
func quotesEscapedByCharacters(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [(line: Int, what: String, fix: String)] {
  let reader = QuotesEscaped(converter: converter)
  reader.walk(tree)
  return reader.found
}

/// The calls that give a text whose `quote` is replaced by `replacement`, the expression of a String as it is written.
private func mend(of quote: Unicode.Scalar, by replacement: String, atMost: String? = nil) -> String
{
  let written = quote == "\"" || quote == "\\" ? "\\\(quote)" : "\(quote)"
  let bound = atMost.map { "maxSplits: \($0), " } ?? ""
  return
    ".unicodeScalars.split(separator: \"\(written)\", \(bound)omittingEmptySubsequences: false)"
    + ".map(String.init).joined(\(replacement == "\"\"" ? "" : "separator: \(replacement)"))"
}

private func whatIsMissed(_ found: [Unicode.Scalar]) -> String {
  var each: [String] = []
  for quote in found.map(String.init) where !each.contains(quote) { each.append(quote) }
  return
    "looks for \(each.joined(separator: " and ")) by Characters, and one with a combining mark after it (U+0301) is "
    + "another Character: it is passed over, and what reads the text by bytes, a shell or a database, takes it for a "
    + "quote or a backslash of its own"
}

/// The one scalar of a literal, however it is written, where that is a quote or a backslash.
private func quote(in expression: ExprSyntax?) -> Unicode.Scalar? {
  var written = expression?.as(StringLiteralExprSyntax.self)?.representedLiteralValue
  if let pattern = expression?.as(RegexLiteralExprSyntax.self)?.regex.text {
    // a \ before a quote or another \ is the pattern's own
    written =
      pattern.unicodeScalars.count == 2 && pattern.hasPrefix("\\")
      ? String(pattern.dropFirst()) : pattern == "\\" ? nil : pattern
  }
  guard let scalars = written?.unicodeScalars, scalars.count == 1, let only = scalars.first,
    quotes.contains(only)
  else { return nil }
  return only
}

/// The expression on one line, `…` where it has more.
private func onOneLine(_ expression: some SyntaxProtocol) -> String {
  let text = expression.trimmedDescription
  return text.contains(where: \.isNewline) ? "…" : text
}

/// One replacement in a row of them: a call, or the two of `components(separatedBy:).joined(separator:)`.
private struct Replacement {
  /// What it is called on, nil where that is `self`, not written.
  let base: ExprSyntax?
  /// Where its first name stands.
  let name: TokenSyntax
  let written: String
  /// The quote it replaces by Characters, nil where it replaces something else, or finds each quote.
  private(set) var quote: Unicode.Scalar?
  /// What stands in its place; `written` where `quote` is nil.
  private(set) var mended: String
  /// Whether it changes the text it is called on, and gives none.
  let isInPlace: Bool
  /// What the mend takes for granted of the types, which the syntax does not tell.
  private(set) var takenForGranted: [String] = []
  /// The part of the text it is kept to, where one is given.
  private(set) var range: String?

  init?(_ call: FunctionCallExprSyntax) {
    var (calls, name, base) = ([call], Self.name(of: call), Self.base(of: call))
    if name?.text == "joined", let cut = base?.as(FunctionCallExprSyntax.self),
      let nameOfTheCut = Self.name(of: cut), ["components", "split"].contains(nameOfTheCut.text)
    {
      (calls, name, base) = ([cut, call], nameOfTheCut, Self.base(of: cut))
    }
    guard let name,
      ["replacing", "replace", "replacingOccurrences", "components", "split"].contains(name.text),
      calls.count == 2 || !["components", "split"].contains(name.text)
    else { return nil }
    self.name = name
    self.base = base
    isInPlace = name.text == "replace"
    let texts = calls.map { call in
      let arguments = call.arguments.map {
        ($0.label.map { "\($0.text): " } ?? "") + onOneLine($0.expression)
      }.joined(separator: ", ")
      return "\(Self.name(of: call)?.text ?? "")(\(arguments))"
        + (call.trailingClosure == nil ? "" : " {…}")
    }
    written = (base == nil ? "" : ".") + texts.joined(separator: ".")
    mended = written
    guard calls.allSatisfy({ $0.trailingClosure == nil }), !Self.isAView(base) else { return }
    let given = calls.map { call in
      Dictionary(
        call.arguments.map { ($0.label?.text ?? "", $0.expression) }, uniquingKeysWith: { $1 })
    }
    let first = given[0]
    let replacement: ExprSyntax?
    switch name.text {
    case "components":
      quote = OneGate.quote(in: first["separatedBy"])
      replacement = given[1]["separator"]
    case "split":
      // of scalars too "'" may be the separator, but no literal then joins the parts
      guard first["omittingEmptySubsequences"]?.trimmedDescription == "false",
        given[1]["separator"]?.is(StringLiteralExprSyntax.self) == true
      else { return }
      quote = OneGate.quote(in: first["separator"])
      replacement = given[1]["separator"]
    case "replacingOccurrences":
      // .literal and .regularExpression find each quote; what others do is not known here
      guard first["options"].map({ $0.trimmedDescription == "[]" }) ?? true else { return }
      quote = OneGate.quote(in: first["of"])
      replacement = first["with"]
    default:
      quote = OneGate.quote(in: first[""])
      replacement = first["with"]
      if replacement == nil { quote = nil }
    }
    guard let quote else { return }
    let bound = first["maxReplacements"] ?? first["maxSplits"]
    mended = String(
      mend(of: quote, by: replacement.map(onOneLine) ?? "\"\"", atMost: bound.map(onOneLine))
        .dropFirst(base == nil ? 1 : 0))
    if let replacement, !replacement.is(StringLiteralExprSyntax.self) {
      let given = onOneLine(replacement)
      takenForGranted.append("String(\(given)) for \(given) where that is a Substring")
    }
    if let list = base?.as(FunctionCallExprSyntax.self)?.calledExpression.trimmedDescription,
      ["Array", "ContiguousArray"].contains(list)
    {
      takenForGranted.append("the text itself for the \(list) of its Characters")
    }
    range = (first["range"] ?? first["subrange"]).map(onOneLine).flatMap { $0 == "nil" ? nil : $0 }
  }

  private static func name(of call: FunctionCallExprSyntax) -> TokenSyntax? {
    call.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName
      ?? call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName
  }

  private static func base(of call: FunctionCallExprSyntax) -> ExprSyntax? {
    call.calledExpression.as(MemberAccessExprSyntax.self)?.base
  }

  /// Whether it is written as a view of scalars or of bytes, a list of one, or what a replacement in one gives.
  private static func isAView(_ expression: ExprSyntax?) -> Bool {
    if let member = expression?.as(MemberAccessExprSyntax.self) {
      return ["unicodeScalars", "utf8", "utf16"].contains(member.declName.baseName.text)
    }
    guard let call = expression?.as(FunctionCallExprSyntax.self) else { return false }
    if ["Array", "ContiguousArray", "Data"].contains(call.calledExpression.trimmedDescription) {
      return isAView(call.arguments.first?.expression)
    }
    return name(of: call)?.text == "replacing" && isAView(base(of: call))
  }
}

private final class QuotesEscaped: SyntaxVisitor {
  private(set) var found: [(line: Int, what: String, fix: String)] = []
  private let converter: SourceLocationConverter
  /// The calls told of with one that stands after them in their row.
  private var toldOf: Set<SyntaxIdentifier> = []

  init(converter: SourceLocationConverter) {
    self.converter = converter
    super.init(viewMode: .sourceAccurate)
  }

  private func line(of node: some SyntaxProtocol) -> Int {
    converter.location(for: node.positionAfterSkippingLeadingTrivia).line
  }

  // MARK: Calls

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    lookAtAClosure(of: node)
    guard !toldOf.contains(node.id) else { return .visitChildren }
    var row: [Replacement] = []
    var next: FunctionCallExprSyntax? = node
    while let call = next, let replacement = Replacement(call) {
      toldOf.insert(call.id)
      row.insert(replacement, at: 0)
      next = replacement.base?.as(FunctionCallExprSyntax.self)
    }
    // one kept to a range is no part of a row, as the others go over the whole text
    for part in row.split(whereSeparator: { $0.range != nil }) { tell(part) }
    for alone in row where alone.range != nil { tell([alone]) }
    return .visitChildren
  }

  /// Tells of a row from its first quote to its last: what stands between is written again, as the order matters.
  private func tell(_ whole: ArraySlice<Replacement>) {
    guard let start = whole.firstIndex(where: { $0.quote != nil }),
      let end = whole.lastIndex(where: { $0.quote != nil })
    else { return }
    let row = whole[start...end]
    let first = whole[start]
    var mended = row.map(\.mended).joined()
    var notes = row.flatMap(\.takenForGranted)
    if first.isInPlace {
      let text = first.base.map(onOneLine) ?? "self"
      // m?.replace(…) is m = m?.…
      let changed = text.hasSuffix("?") ? String(text.dropLast()) : text
      mended = "\(changed) = \(first.base == nil ? "" : text)\(mended)"
      notes.append("Substring(…) around what is given to \(changed) where that is a Substring")
      if changed.contains("?") { notes.append("the text unwrapped first, in an if let") }
    }
    if mended.contains("…") { notes.append("what stands there now for each …") }
    if let range = first.range {
      notes.append(
        "the text in \(range) alone looked at, and what stands before and after it put back beside it"
      )
    }
    let written = row.map(\.written).joined()
    found.append(
      (
        line(of: first.name), "\(written) \(whatIsMissed(row.compactMap(\.quote)))",
        "write \(mended) in its place"
          + (notes.isEmpty ? "" : ", with \(notes.joined(separator: ", and "))")
      ))
  }

  // MARK: Loops

  override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
    if let element = node.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
      isAText(node.sequence)
    {
      tell(node, of: node.sequence, element: element, in: Syntax(node.body), called: "the loop")
    }
    return .visitChildren
  }

  /// `text.map { $0 == "'" ? … : … }` and its like.
  private func lookAtAClosure(of call: FunctionCallExprSyntax) {
    guard let member = call.calledExpression.as(MemberAccessExprSyntax.self),
      let text = member.base, isAText(text),
      ["map", "flatMap", "compactMap", "reduce"].contains(member.declName.baseName.text),
      let closure = call.trailingClosure
        ?? call.arguments.last?.expression.as(ClosureExprSyntax.self)
    else { return }
    let place = member.declName.baseName.text == "reduce" ? 1 : 0
    var names: [String] = []
    switch closure.signature?.parameterClause {
    case .simpleInput(let list)?: names = list.map(\.name.text)
    case .parameterClause(let clause)?:
      names = clause.parameters.map { ($0.secondName ?? $0.firstName).text }
    case nil: names = ["$0", "$1"]
    }
    guard names.indices.contains(place) else { return }
    tell(
      call, of: text, element: names[place], in: Syntax(closure.statements),
      called: "\(member.declName.baseName.text)'s closure")
  }

  private func tell(
    _ node: some SyntaxProtocol, of text: ExprSyntax, element: String, in body: Syntax,
    called: String
  ) {
    let escapes = EscapesWritten(of: element)
    escapes.walk(body)
    if escapes.found.isEmpty { return }
    let source = text.trimmedDescription
    found.append(
      (
        line(of: node), "\(called) over \(source) \(whatIsMissed(escapes.found))",
        "go over \(source).unicodeScalars in place of \(source), and append \(element) to a String named out by "
          + "out.unicodeScalars.append(\(element)); String(\(element)) stays as it is, and a list of Characters is one "
          + "of scalars, [\(element)] or Array(\"…\".unicodeScalars), of which String(String.UnicodeScalarView(list)) "
          + "makes a text"
      ))
  }

  /// Whether the syntax tells that it is a String or a Substring: `self` in an extension of one, or a name that the
  /// function around it declares once, with its type written or a literal given.
  private func isAText(_ expression: ExprSyntax) -> Bool {
    guard let name = expression.as(DeclReferenceExprSyntax.self)?.baseName.text else {
      return false
    }
    var above = expression.parent
    while let here = above {
      above = here.parent
      if name == "self" {
        if let extended = here.as(ExtensionDeclSyntax.self)?.extendedType {
          return textTypes.contains(extended.trimmedDescription)
        }
        if here.asProtocol((any DeclGroupSyntax).self) != nil { return false }
        continue
      }
      if here.is(MemberBlockSyntax.self) { return false }
      guard
        here.is(FunctionDeclSyntax.self) || here.is(InitializerDeclSyntax.self)
          || here.is(ClosureExprSyntax.self) || here.is(AccessorBlockSyntax.self)
          || here.is(SourceFileSyntax.self)
      else { continue }
      let declarations = Declarations(of: name)
      declarations.walk(here)
      if !declarations.areTexts.isEmpty { return declarations.areTexts == [true] }
    }
    return false
  }
}

private let textTypes: Set = [
  "String", "Substring", "Swift.String", "Swift.Substring", "StringProtocol", "some StringProtocol",
]

/// Each declaration of a name within a node, and whether it is seen to be of a text.
private final class Declarations: SyntaxVisitor {
  private(set) var areTexts: [Bool] = []
  private let name: String

  init(of name: String) {
    self.name = name
    super.init(viewMode: .sourceAccurate)
  }

  private func add(_ declared: TokenSyntax, _ type: TypeSyntax?) {
    guard declared.text == name else { return }
    // inout, borrowing and their like stand before the type
    let bare = type?.as(AttributedTypeSyntax.self)?.baseType ?? type
    areTexts.append(bare.map { textTypes.contains($0.trimmedDescription) } ?? false)
  }

  override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
    let binding = node.parent?.as(PatternBindingSyntax.self)
    if node.identifier.text == name, binding?.typeAnnotation == nil,
      binding?.initializer?.value.is(StringLiteralExprSyntax.self) == true
    {
      areTexts.append(true)
    } else {
      add(node.identifier, binding?.typeAnnotation?.type)
    }
    return .visitChildren
  }
  override func visit(_ node: FunctionParameterSyntax) -> SyntaxVisitorContinueKind {
    add(node.secondName ?? node.firstName, node.ellipsis == nil ? node.type : nil)
    return .visitChildren
  }
  override func visit(_ node: ClosureParameterSyntax) -> SyntaxVisitorContinueKind {
    add(node.secondName ?? node.firstName, node.type)
    return .visitChildren
  }
  override func visit(_ node: ClosureShorthandParameterSyntax) -> SyntaxVisitorContinueKind {
    add(node.name, nil)
    return .visitChildren
  }
}

/// The quotes that a loop's body escapes where its element is one: in the branch of an `if`, a `switch` or a `? :` that
/// compares the two, it writes a literal of quotes and backslashes alone.
private final class EscapesWritten: SyntaxVisitor {
  private var compared: [Unicode.Scalar] = []
  private var holdsAnEscape = false
  private let element: String

  init(of element: String) {
    self.element = element
    super.init(viewMode: .sourceAccurate)
  }

  var found: [Unicode.Scalar] { holdsAnEscape ? compared : [] }

  /// `$0` is another in a closure within.
  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
    element.hasPrefix("$") ? .skipChildren : .visitChildren
  }

  override func visit(_ node: IfExprSyntax) -> SyntaxVisitorContinueKind {
    let compared = node.conditions.flatMap { condition -> [Unicode.Scalar] in
      guard case .expression(let expression) = condition.condition else { return [] }
      let elements = expression.as(SequenceExprSyntax.self).map { Array($0.elements) }
      return quotesCompared(in: (elements ?? [expression])[...])
    }
    add(compared, writing: literals(writtenBy: node.body.statements))
    return .visitChildren
  }

  override func visit(_ node: SwitchExprSyntax) -> SyntaxVisitorContinueKind {
    guard node.subject.trimmedDescription == element else { return .visitChildren }
    for case .switchCase(let one) in node.cases {
      guard case .case(let label) = one.label else { continue }
      let compared = label.caseItems.compactMap {
        quote(in: $0.pattern.as(ExpressionPatternSyntax.self)?.expression)
      }
      add(compared, writing: literals(writtenBy: one.statements))
    }
    return .visitChildren
  }

  override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
    let elements = Array(node.elements)
    if let at = elements.firstIndex(where: { $0.is(UnresolvedTernaryExprSyntax.self) }),
      let ternary = elements[at].as(UnresolvedTernaryExprSyntax.self)
    {
      add(quotesCompared(in: elements[..<at]), writing: literals(in: ternary.thenExpression))
    }
    return .visitChildren
  }

  /// `c == "'"`, `"'" == c`, `"'\"".contains(c)` and `["'", "\""].contains(c)`, one or more of them.
  private func quotesCompared(in elements: ArraySlice<ExprSyntax>) -> [Unicode.Scalar] {
    elements.indices.flatMap { at -> [Unicode.Scalar] in
      if elements[at].as(BinaryOperatorExprSyntax.self)?.operator.text == "==",
        at > elements.startIndex, at + 1 < elements.endIndex
      {
        let sides = [elements[at - 1], elements[at + 1]]
        guard sides.contains(where: { $0.trimmedDescription == element }) else { return [] }
        return sides.compactMap { quote(in: $0) }
      }
      guard let call = elements[at].as(FunctionCallExprSyntax.self),
        let member = call.calledExpression.as(MemberAccessExprSyntax.self),
        member.declName.baseName.text == "contains", call.arguments.count == 1,
        call.arguments.first?.expression.trimmedDescription == element
      else { return [] }
      if let list = member.base?.as(ArrayExprSyntax.self) {
        return list.elements.compactMap { quote(in: $0.expression) }
      }
      let text = member.base?.as(StringLiteralExprSyntax.self)?.representedLiteralValue ?? ""
      return text.unicodeScalars.filter(quotes.contains)
    }
  }

  /// The literals that a branch writes: by `+=`, by `append`, or as its value. One that is compared, looked for or
  /// printed is none.
  private func literals(writtenBy statements: CodeBlockItemListSyntax) -> [StringLiteralExprSyntax]
  {
    statements.flatMap { statement -> [StringLiteralExprSyntax] in
      if let returned = statement.item.as(ReturnStmtSyntax.self)?.expression {
        return literals(in: returned)
      }
      guard let expression = statement.item.as(ExprSyntax.self) else { return [] }
      if let sequence = expression.as(SequenceExprSyntax.self)?.elements,
        sequence.dropFirst().first?.as(BinaryOperatorExprSyntax.self)?.operator.text == "+="
      {
        return literals(inASum: sequence.dropFirst(2))
      }
      if let call = expression.as(FunctionCallExprSyntax.self),
        call.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text == "append"
      {
        return call.arguments.flatMap { literals(in: $0.expression) }
      }
      return statements.count == 1 ? literals(in: expression) : []
    }
  }

  private func literals(inASum elements: some Sequence<ExprSyntax>) -> [StringLiteralExprSyntax] {
    let operators = elements.compactMap { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }
    return operators.allSatisfy { $0 == "+" } ? elements.flatMap { literals(in: $0) } : []
  }

  /// The literals that a value is made of.
  private func literals(in value: ExprSyntax) -> [StringLiteralExprSyntax] {
    if let literal = value.as(StringLiteralExprSyntax.self) { return [literal] }
    if let sum = value.as(SequenceExprSyntax.self) { return literals(inASum: sum.elements) }
    if let list = value.as(ArrayExprSyntax.self) {
      return list.elements.flatMap { literals(in: $0.expression) }
    }
    guard let call = value.as(FunctionCallExprSyntax.self),
      ["Array", "String", "Substring", "Character"].contains(
        call.calledExpression.trimmedDescription)
    else { return [] }
    return call.arguments.flatMap { literals(in: $0.expression) }
  }

  private func add(_ quotes: [Unicode.Scalar], writing literals: [StringLiteralExprSyntax]) {
    for quote in quotes {
      let written = literals.compactMap { text(of: $0, for: quote) }
      if written.isEmpty { continue }
      compared.append(quote)
      // a quote alone is the element as it is
      if written.contains(where: { $0 != String(quote) }) { holdsAnEscape = true }
    }
  }

  /// What the literal writes for `quote`, which the element stands for in it, where that is quotes and backslashes alone.
  private func text(of literal: StringLiteralExprSyntax, for quote: Unicode.Scalar) -> String? {
    var text = literal.representedLiteralValue ?? ""
    if literal.representedLiteralValue == nil {
      for segment in literal.segments {
        switch segment {
        case .stringSegment(let written):
          // each \ and quote of a segment stands behind a \ in a literal with no #
          guard literal.openingPounds == nil,
            let value = StringLiteralExprSyntax(
              openingQuote: .stringQuoteToken(), segments: [.stringSegment(written)],
              closingQuote: .stringQuoteToken()
            ).representedLiteralValue
          else { return nil }
          text += value
        case .expressionSegment(let interpolated):
          guard interpolated.expressions.trimmedDescription == element else { return nil }
          text.unicodeScalars.append(quote)
        }
      }
    }
    return !text.isEmpty && text.unicodeScalars.allSatisfy(quotes.contains) ? text : nil
  }
}
