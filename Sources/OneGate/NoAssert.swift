import SwiftSyntax

/// Each `assert` and `assertionFailure`, with `Swift.` before it or not, that a release build leaves out: the state it
/// tells of goes on there, and nobody is told. One in the clause of an `#if DEBUG` says itself that it is of a debug build
/// alone, and one in a file that declares something of its name may be that. In `isTestSupport`, a target that tests alone
/// are built of, a stop would end the tests' process, so the one way out there is an error.
func assertsOfADebugBuild(
  in tree: SourceFileSyntax, isTestSupport: Bool, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = Asserts(isTestSupport: isTestSupport, converter: converter)
  reader.walk(tree)
  return reader.found.filter { !reader.declared.contains($0.function) }.map(\.place)
}

private final class Asserts: SyntaxVisitor {
  private(set) var found: [(function: String, place: FoundInSwift)] = []
  /// The names of the file's own functions, parameters and variables.
  private(set) var declared: Set<String> = []
  private let isTestSupport: Bool
  private let converter: SourceLocationConverter

  init(isTestSupport: Bool, converter: SourceLocationConverter) {
    self.isTestSupport = isTestSupport
    self.converter = converter
    super.init(viewMode: .sourceAccurate)
  }

  override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
    declared.insert(node.name.text)
    return .visitChildren
  }
  override func visit(_ node: FunctionParameterSyntax) -> SyntaxVisitorContinueKind {
    declared.insert((node.secondName ?? node.firstName).text)
    return .visitChildren
  }
  override func visit(_ node: ClosureParameterSyntax) -> SyntaxVisitorContinueKind {
    declared.insert((node.secondName ?? node.firstName).text)
    return .visitChildren
  }
  override func visit(_ node: ClosureShorthandParameterSyntax) -> SyntaxVisitorContinueKind {
    declared.insert(node.name.text)
    return .visitChildren
  }
  override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
    declared.insert(node.identifier.text)
    return .visitChildren
  }

  override func visit(_ node: IfConfigClauseSyntax) -> SyntaxVisitorContinueKind {
    if let condition = node.condition { return isDebug(condition) ? .skipChildren : .visitChildren }
    // the #else of an #if !DEBUG
    let first = node.parent?.as(IfConfigClauseListSyntax.self)?.first?.condition
    let not = first.map(withoutParentheses)?.as(PrefixOperatorExprSyntax.self)
    return not?.operator.text == "!" && not.map { isDebug($0.expression) } == true
      ? .skipChildren : .visitChildren
  }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    // the standard library's gives its condition and its message no label
    guard let stop = Stop(node, among: ["assert", "assertionFailure"]),
      node.arguments.allSatisfy({ ["file", "line", nil].contains($0.label?.text) })
    else { return .visitChildren }
    found.append(
      (
        stop.function,
        (
          converter.location(for: node.positionAfterSkippingLeadingTrivia).line,
          "a release build leaves \(stop.function) out, so what it tells of goes on there and nobody is told",
          mend(of: stop)
        )
      ))
    return .visitChildren
  }

  /// The two ways out, each as code: which one it is hangs on what the program can still do.
  private func mend(of stop: Stop) -> String {
    if isTestSupport { return mendInTestSupport(of: stop) }
    // a + after a ? : or another operator would be of its last part alone
    let isOne = stop.message.map {
      $0.is(StringLiteralExprSyntax.self) || $0.is(DeclReferenceExprSyntax.self)
        || $0.is(FunctionCallExprSyntax.self) || $0.is(MemberAccessExprSyntax.self)
    }
    let given = stop.message?.trimmedDescription ?? "\"…\""
    let message = isOne == false ? "(\(given))" : given
    let told = "FileHandle.standardError.write(Data((\(message) + \"\\n\").utf8))"
    var ends = stop.written(calling: "fatalError")
    var goesOn = stop.held.map { "if !(\($0)) { \(told) }" } ?? told
    let isCut = ends.contains("\n") || goesOn.contains("\n")
    if isCut {
      ends = stop.held == nil ? "fatalError(…)" : "guard … else { fatalError(…) }"
      goesOn =
        (stop.held == nil ? "" : "if !(…) { ")
        + "FileHandle.standardError.write(Data((… + \"\\n\").utf8))"
        + (stop.held == nil ? "" : " }")
    }
    return
      "where the program cannot go on, write \(ends)"
      + (stop.stopsWhatFollows
        ? ", and delete the statements after it, which never run and which the compiler then warns of"
        : "")
      + "; where it can, write \(goesOn), with import Foundation, or tell the program's own log the same"
      + (stop.held == nil
        ? ", and leave the statements after it"
        : ", and return or throw there where what follows needs what was asserted")
      + (stop.isAStatement
        ? ""
        : "; each is a statement of its own, so the expression that holds this one is written as an if first")
      + (isCut ? "; each … is what stands there now, in its order" : "")
      + (stop.saysWhy
        ? ""
        : "; \(isCut ? "for the message, which is not given, write" : "in place of … write") what was found broken")
  }
  private func mendInTestSupport(of stop: Stop) -> String {
    let ends = stop.written(calling: "fatalError")
    let thrown = ends.replacing("Swift.fatalError(", with: "fatalError(")
      .replacing("fatalError(", with: "throw WrongInATest(description: ")
    return
      "tests alone depend on this file's target, so the test is to fail and not to stop: write "
      + (ends.contains("\n")
        ? "\(stop.held == nil ? "" : "guard … else { ")throw WrongInATest(description: …)\(stop.held == nil ? "" : " }")"
        : thrown)
      + ", \(whereAnErrorIsThrown)"
  }
}

private func withoutParentheses(_ condition: ExprSyntax) -> ExprSyntax {
  guard let tuple = condition.as(TupleExprSyntax.self), tuple.elements.count == 1,
    let only = tuple.elements.first
  else { return condition }
  return withoutParentheses(only.expression)
}

/// Whether a condition holds in a debug build alone: `DEBUG`, or that and something else.
private func isDebug(_ condition: ExprSyntax) -> Bool {
  let condition = withoutParentheses(condition)
  guard let row = condition.as(SequenceExprSyntax.self)?.elements else {
    return condition.trimmedDescription == "DEBUG"
  }
  let operators = row.compactMap { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }
  return operators.allSatisfy { $0 == "&&" } && row.contains { isDebug($0) }
}
