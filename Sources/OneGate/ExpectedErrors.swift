import SwiftSyntax

/// Each expectation of a test that any error meets, a misspelt file's name among them: `#expect` or `#require` with
/// `throws: (any Error).self`, however that is written, whose value nothing reads, one whose `throws:` closure takes every
/// error, and a `do` that records an issue where nothing is thrown and catches all without a word.
func expectationsOfAnyError(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = AnyErrorExpected(converter: converter)
  reader.walk(tree)
  return reader.found
}

private final class AnyErrorExpected: SyntaxVisitor {
  private(set) var found: [FoundInSwift] = []
  private let converter: SourceLocationConverter

  init(converter: SourceLocationConverter) {
    self.converter = converter
    super.init(viewMode: .sourceAccurate)
  }

  private func add(_ node: some SyntaxProtocol, _ what: String, fix: String) {
    found.append(
      (
        converter.location(for: node.positionAfterSkippingLeadingTrivia).line,
        "\(what) is met by any error, one of the test's own among them, as of a misspelt file name",
        fix
      ))
  }

  override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
    let macro = "#\(node.macroName.text)"
    guard ["#expect", "#require"].contains(macro) else { return .visitChildren }
    let written = Expectation(macro, node)
    if let type = node.arguments.first(where: { $0.label?.text == "throws" })?.expression,
      isAnyError(type), !isRead(Syntax(node)), !mayBeAnotherError(type)
    {
      let any = chainOnOneLine(type)
      add(
        node, "\(macro)(throws: \(any))",
        fix:
          "write KiteError.self in place of \(any), KiteError being the type that the code is to throw, or, where that "
          + "is Equatable, the case, KiteError.torn"
          + (written.old == written.new
            ? "" : "; and \(written.new) in place of \(written.old), \(asNoTest)")
          + ". \(whatElse(isInATest: written.isInATest))")
    } else if let judge = node.additionalTrailingClosures.first(where: { $0.label.text == "throws" }
    ),
      takesAll(judge.closure)
    {
      let given = GivenToAnExpectation(node)
      add(
        node, "\(macro) { … } throws: \(onOneLine(judge.closure).text)",
        fix:
          "write \(theType(written.new, keeping: given.arguments)) in place of \(written.old)\(given.inParentheses), and "
          + "delete throws: and its closure"
          + (written.old == written.new ? "" : ", \(asNoTest)")
          + (given.isCut ? "; … is what stands in the parentheses now" : "")
          + ". \(whatElse(isInATest: written.isInATest))")
    }
    return .visitChildren
  }

  override func visit(_ node: DoStmtSyntax) -> SyntaxVisitorContinueKind {
    // no other clause judges the error, and this one says nothing of it
    guard node.throwsClause == nil, node.catchClauses.count == 1,
      let clause = node.catchClauses.first,
      clause.catchItems.isEmpty, clause.body.statements.isEmpty,
      node.body.statements.last(where: { !isABareReturn($0.item) }).map({
        isARecordedIssue($0.item)
      }) == true
    else { return .visitChildren }
    let isInATest = helperOfTests(around: node) == nil
    let awaiting = holdsAnAwait(node.body) ? "await " : ""
    add(
      node, "a do that records an issue where nothing is thrown, with catch {},",
      fix:
        "write \(theType(isInATest ? "\(awaiting)#expect" : "try \(awaiting)#require")) { … } in place of the do and its catch, … "
        + "being what the do holds before the issue"
        + (node.body.statements.contains { $0.item.is(VariableDeclSyntax.self) }
          ? ", where a let that the issue alone read is written _ =" : "")
        + (isInATest ? "" : ", \(asNoTest)") + ". \(whatElse(isInATest: isInATest))")
    return .visitChildren
  }
}

/// Whether a bare `Error` may be another than Swift's: the file names a type of its own so, or an extension stands around
/// it, whose type may hold one.
private func mayBeAnotherError(_ expression: ExprSyntax) -> Bool {
  guard chainOnOneLine(expression).wholeMatch(of: /\(*Error\)*\.self/) != nil else {
    return false
  }
  var above = expression.parent
  while let here = above {
    if here.is(ExtensionDeclSyntax.self) { return true }
    if let file = here.as(SourceFileSyntax.self) {
      return file.tokens(viewMode: .sourceAccurate).contains { token in
        token.text == "Error"
          && (token.parent?.asProtocol((any NamedDeclSyntax).self)?.name.id == token.id)
      }
    }
    above = here.parent
  }
  return false
}

/// `arguments` are those that stand there already, a comment and a `sourceLocation:`, which Swift Testing takes behind the
/// error in the same order.
private func theType(_ macro: String, keeping arguments: String? = nil) -> String {
  let kept = arguments.map { ", \($0)" } ?? ""
  return
    "\(macro)(throws: KiteError.self\(kept)), KiteError being the type that the code is to throw, or, where that is "
    + "Equatable, the case, \(macro)(throws: KiteError.torn\(kept)),"
}

/// What an expectation is given before its closures: its parentheses as they are written, "" where it has none, and what
/// they hold, nil where that is nothing, `…` for what stands on several lines.
private struct GivenToAnExpectation {
  let inParentheses: String
  let arguments: String?
  let isCut: Bool

  init(_ node: MacroExpansionExprSyntax) {
    guard let left = node.leftParen, let right = node.rightParen else {
      (inParentheses, arguments, isCut) = ("", nil, false)
      return
    }
    let written = "\(left)\(node.arguments)\(right.trimmed)"
    isCut = onOneLine(written).isCut
    inParentheses = isCut ? "(…)" : written
    arguments =
      node.arguments.isEmpty ? nil : isCut ? "…" : node.arguments.trimmedDescription
  }
}

/// How the type is found, and the way out where it is another module's own: a value that is read is no finding.
private func whatElse(isInATest: Bool) -> String {
  "Which it is, "
    + (isInATest
      ? "the failure of #expect(throws: Never.self) in its place says"
      : "a test's failure says where the call stands there without the expectation")
    + ". Where the test cannot name the type, hold what the error says: let error = try #require(throws: (any Error).self) "
    + "{ … }, then \(isInATest ? "#expect" : "try #require")(\"\\(error)\".contains(\"no such kite\"))"
}

/// Why it is no `#expect`, which `test-decides` refuses there.
private let asNoTest = "in a function that throws, as this one is no @Test"

/// The macro of an expectation as it is written, and as its mend has it, with the `try` and the `await` before each where
/// they change.
private struct Expectation {
  let isInATest: Bool
  let old: String
  let new: String

  init(_ macro: String, _ node: MacroExpansionExprSyntax) {
    isInATest = helperOfTests(around: node) == nil
    if isInATest || macro != "#expect" {
      (old, new) = (macro, macro)
      return
    }
    let awaits = node.parent?.is(AwaitExprSyntax.self) == true
    let tries = (awaits ? node.parent?.parent : node.parent)?.is(TryExprSyntax.self) == true
    old = awaits && !tries ? "await #expect" : "#expect"
    new = tries ? "#require" : awaits ? "try await #require" : "try #require"
  }
}

/// `(any Error).self` and `Error.self`, with `Swift.` before the name or not.
private func isAnyError(_ expression: ExprSyntax) -> Bool {
  guard let member = expression.as(MemberAccessExprSyntax.self),
    member.declName.baseName.text == "self", let type = member.base
  else { return false }
  return chainOnOneLine(type).wholeMatch(of: /\(*(?:any )?(?:Swift\.)?Error\)*/) != nil
}

/// `{ _ in true }` and `{ _ in return true }`.
private func takesAll(_ closure: ClosureExprSyntax) -> Bool {
  guard closure.statements.count == 1, let only = closure.statements.first?.item else {
    return false
  }
  let value = only.as(ReturnStmtSyntax.self)?.expression ?? only.as(ExprSyntax.self)
  return value?.as(BooleanLiteralExprSyntax.self)?.literal.tokenKind == .keyword(.true)
}

private func isABareReturn(_ item: CodeBlockItemSyntax.Item) -> Bool {
  item.as(ReturnStmtSyntax.self).map { $0.expression == nil } == true
}

/// `Issue.record(…)` and `#expect(Bool(false), …)`.
private func isARecordedIssue(_ item: CodeBlockItemSyntax.Item) -> Bool {
  if let call = item.as(FunctionCallExprSyntax.self) {
    return chainOnOneLine(call.calledExpression) == "Issue.record"
  }
  let macro = item.as(MacroExpansionExprSyntax.self)
  return macro.map { ["expect", "require"].contains($0.macroName.text) } == true
    && ["false", "Bool(false)"].contains((macro?.arguments.first?.expression).map(chainOnOneLine))
}

/// Whether something may read the value of the expression: it is given a name or to a call, returned, or the one
/// expression of a closure whose own value may be read. `_ =` reads nothing.
private func isRead(_ node: Syntax) -> Bool {
  var here = node
  while let above = here.parent {
    if above.is(TryExprSyntax.self) || above.is(AwaitExprSyntax.self)
      || above.is(UnsafeExprSyntax.self) || above.is(ExpressionStmtSyntax.self)
    {
      here = above
      continue
    }
    if let row = above.as(ExprListSyntax.self) {
      return !(row.count == 3 && row.first?.is(DiscardAssignmentExprSyntax.self) == true)
    }
    guard above.is(CodeBlockItemSyntax.self) else { return true }
    guard let list = above.parent?.as(CodeBlockItemListSyntax.self), list.count == 1,
      let holder = list.parent
    else { return false }
    if let closure = holder.as(ClosureExprSyntax.self) {
      // the call the closure is given to answers what it does, or not: the syntax does not tell
      var call = closure.parent
      while let given = call, !given.is(FunctionCallExprSyntax.self) {
        if given.is(CodeBlockItemSyntax.self) || given.is(MacroExpansionExprSyntax.self) {
          return true
        }
        call = given.parent
      }
      guard let call else { return true }
      here = call
      continue
    }
    // a function gives back its one expression where it says that it gives something
    if let function = holder.parent?.as(FunctionDeclSyntax.self) {
      return function.signature.returnClause != nil
    }
    // so does a getter
    if holder.is(AccessorBlockSyntax.self) { return true }
    if let accessor = holder.parent?.as(AccessorDeclSyntax.self) {
      return accessor.accessorSpecifier.text == "get"
    }
    // and an if and a switch that are values themselves
    let choice =
      holder.is(SwitchCaseSyntax.self) ? holder.parent?.parent : holder.parent
    guard let choice, choice.is(IfExprSyntax.self) || choice.is(SwitchExprSyntax.self) else {
      return false
    }
    here = choice
  }
  return false
}
