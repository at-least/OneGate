import SwiftSyntax

// Swift 6.4 numbers a closure by its place among those of the body it stands in, and its name holds that body, the
// number and the type, but neither what it captures nor what it does. In the body of a closure it numbers what a macro's
// expansion holds from anew: from 0, or from as many as the body declares of one name (a parameter, a `let`, the hidden
// variable of a `for`). The first that is compiled under a name is then run for both, with no warning; where the two
// differ in how they are called or in what they capture, the compiler stops with "function type mismatch" instead.
// https://github.com/swiftlang/swift/issues/93626 tells of it. Its mend is on the branch of 6.5 and not in 6.4.4.
// aClosureInAMacrosArgumentIsStillCompiledUnderAnothersName (Tests/OneGateAcceptance) shows the fault, and fails once
// this machine's Swift has the mend. What is found here is what trials with 6.4.3 made go wrong.

/// What the compiler makes a closure of, by what the syntax tells of its type.
private enum KindOfClosure: Equatable {
  case written(WrittenType)
  /// What stands right of `&&` or `||`, which is run only where the left does not decide.
  case condition
  /// What stands right of `??`.
  case fallback
  /// The `{ $0.isEmpty }` that `#expect(rows.isEmpty)` is expanded to.
  case readingAProperty
  /// The `{ $0 == $1() }` that `#expect(a == b)` is expanded to.
  case comparing

  init?(ofOperator text: String) {
    switch text {
    case "&&", "||": self = .condition
    case "??": self = .fallback
    default: return nil
    }
  }
}

private struct Closure {
  let kind: KindOfClosure
  let node: Syntax
  /// The outermost macro of the same body whose argument it stands in, or which makes it.
  let macro: MacroExpansionExprSyntax?
}

/// The methods of the standard library that ask their closure for a truth. A method of one's own by one of these names is
/// taken for the library's, as nothing in the syntax tells whose it is.
private let methodsOfAPredicate: Set = [
  "allSatisfy", "contains", "count", "drop", "filter", "first", "firstIndex", "last", "lastIndex",
  "max", "min", "partition", "prefix", "removeAll", "sort", "sorted", "split",
]

/// Those that may throw what their closure throws. A closure given to one is called otherwise
/// than the one a macro makes to read a property, so of two under one name the compiler refuses the second, and nothing
/// runs in another's place.
private let methodsThatRethrow = methodsOfAPredicate.union([
  "compactMap", "flatMap", "forEach", "map", "mapValues",
])

/// Those that give their closure a state it may change, by a parameter that is `inout`.
private let methodsOfAState: Set = ["withLock", "withLockUnchecked"]

/// Those of the standard library that take each argument as a hidden closure.
private let functionsOfHiddenArguments: Set = [
  "assert", "assertionFailure", "fatalError", "precondition", "preconditionFailure",
]

/// Those that never return, so that a body with one may have any result.
private let functionsThatNeverReturn: Set = [
  "_exit", "abort", "exit", "fatalError", "preconditionFailure",
]

/// Those whose expansion holds what is written in them in a closure of a type that nobody writes.
private let macrosOfAPredicate: Set = ["Predicate", "Expression"]

private let expectations: Set = ["expect", "require"]

/// What the rule `closure-beside-a-macro` finds in a file: each macro that holds or makes a closure beside which, in the
/// body of the same closure, one stands that may be of the same type.
func closuresBesideAMacro(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [(line: Int, what: String, fix: String)] {
  let reader = ClosuresOfEachBody(viewMode: .sourceAccurate)
  reader.walk(tree)
  func line(_ node: some SyntaxProtocol) -> Int {
    converter.location(for: node.positionAfterSkippingLeadingTrivia).line
  }
  return reader.closures.values.flatMap { closures in
    let beside = closures.filter { $0.macro == nil }
    let ofMacros = Dictionary(grouping: closures.filter { $0.macro != nil }) { $0.macro?.id }
    return ofMacros.values.compactMap { held -> (line: Int, what: String, fix: String)? in
      let held = held.sorted { $0.node.position < $1.node.position }
      guard let macro = held.first?.macro else { return nil }
      for one in held {
        guard
          let other = beside.first(where: {
            mayBeOfOneType(one, $0) && mayBeOfOneBuild(one.node, $0.node)
          })
        else { continue }
        return (
          line(macro),
          "\(described(one, in: macro)) and \(described(other)) of line \(line(other.node)) stand in one closure's body: "
            + "where their types are the same, which the syntax does not tell, Swift 6.4 may compile both under one "
            + "name, and one's code is run in place of the other's with no warning",
          mend(of: one, in: macro, orOf: line(other.node))
        )
      }
      return nil
    }
  }.sorted { ($0.line, $0.what) < ($1.line, $1.what) }
}

private func mayBeOfOneType(_ ofMacro: Closure, _ other: Closure) -> Bool {
  switch (ofMacro.kind, other.kind) {
  case (.condition, .condition), (.fallback, .fallback): return true
  case (.written(let one), .written(let other)): return one.mayBe(other)
  case (.readingAProperty, .written(let type)):
    // a closure that no call is given is an escaping one, whose type is another
    guard let taker = taker(of: other.node) else { return false }
    return type.mayBe(WrittenType(ofAnExpectations: 1))
      && !(taker.method.map(methodsThatRethrow.contains) ?? false)
  case (.comparing, .written(let type)):
    return type.mayBe(WrittenType(ofAnExpectations: 2)) && taker(of: other.node) != nil
      && other.node.as(ClosureExprSyntax.self).map(callsItsSecondParameter) ?? false
  default: return false
  }
}

/// Whether no `#if` has the two in clauses of which one alone is built.
private func mayBeOfOneBuild(_ one: Syntax, _ other: Syntax) -> Bool {
  func clauses(_ node: Syntax) -> [SyntaxIdentifier: SyntaxIdentifier] {
    var found: [SyntaxIdentifier: SyntaxIdentifier] = [:]
    var above = node.parent
    while let here = above {
      if here.is(IfConfigClauseSyntax.self), let whole = here.parent { found[whole.id] = here.id }
      above = here.parent
    }
    return found
  }
  let ofOther = clauses(other)
  return clauses(one).allSatisfy { whole, clause in ofOther[whole].map { $0 == clause } ?? true }
}

// MARK: What is said of one

private func described(_ closure: Closure, in macro: MacroExpansionExprSyntax? = nil) -> String {
  let expectation = macro.map { "#\($0.macroName.text)" } ?? "the macro"
  let what =
    switch closure.kind {
    case .written: "the closure"
    case .condition, .fallback:
      "what stands right of \(closure.node.trimmedDescription), which the compiler makes a closure of,"
    case .readingAProperty: "the closure that \(expectation) makes to read the property"
    case .comparing: "the closure that \(expectation) makes to compare"
    }
  guard macro != nil else { return what }
  switch closure.kind {
  case .written: return "the closure in \(expectation)"
  case .condition, .fallback: return "\(what) in \(expectation)"
  case .readingAProperty, .comparing: return what
  }
}

/// The text to write: the value that holds the closure as a `let` before the macro, and its name in the macro.
private func mend(of closure: Closure, in macro: MacroExpansionExprSyntax, orOf other: Int)
  -> String
{
  let name: String
  var value: Syntax
  switch closure.kind {
  case .written:
    guard let call = callThatTakes(closure.node, within: macro) else {
      return mendOfABody(closure.node, in: macro, orOf: other)
    }
    (name, value) = ("found", call)
  case .condition, .fallback:
    (name, value) = ("value", closure.node.parent?.parent ?? closure.node)
  case .readingAProperty, .comparing:
    (name, value) = ("holds", macro.arguments.first.map { Syntax($0.expression) } ?? closure.node)
  }
  while let above = value.parent, above.is(TryExprSyntax.self) || above.is(AwaitExprSyntax.self) {
    value = above
  }
  let text = value.trimmedDescription
  let written = macro.trimmedDescription
  guard !written.contains("\n"), written.count <= 200 else {
    return
      "write the value that holds the closure on a line before the macro, let \(name) = …, under any name the body does "
      + "not use yet, with the try or await that covers it, and the name in its place in the macro"
  }
  let mended = written.replacing(text, with: name, maxReplacements: 1)
  return
    "write let \(name) = \(text) on a line before the macro, under any name the body does not use yet, and in the macro "
    + "that name: \(mended)"
    + (mended.contains(/\b(try|await)\b/)
      ? ", with the try or await that it needs moved to the let" : "")
}

/// Of a closure that no call within the macro takes, as the body of `#expect(throws:)`. One that awaits is no function
/// that Swift 6 lets `#expect` take in every body ("risks causing data races"), so the other is.
private func mendOfABody(_ closure: Syntax, in macro: MacroExpansionExprSyntax, orOf other: Int)
  -> String
{
  let ofOther = "write what the closure of line \(other) does as a function in the body"
  if let body = closure.as(ClosureExprSyntax.self), BodyOfAClosure(of: body).awaits {
    return "\(ofOther), and give its name in that closure's place"
  }
  let label =
    closure.parent?.as(MultipleTrailingClosureElementSyntax.self)?.label.text
    ?? closure.parent?.as(LabeledExprSyntax.self)?.label?.text
    ?? (expectations.contains(macro.macroName.text) ? "performing" : nil)
  let (name, function) =
    label == "throws"
    ? ("isExpected", "func isExpected(_ error: any Error) throws -> Bool { … }")
    : ("work", "func work() throws { … }")
  return
    "write what it does as a function in the body, \(function), and give #\(macro.macroName.text) the function's name in "
    + "the closure's place, \(label.map { "\($0): " } ?? "")\(name); or \(ofOther)"
}

/// The call that the closure is given to, or the last of a chain of such calls: `rows.filter { … }.map { … }`.
private func callThatTakes(_ closure: Syntax, within macro: MacroExpansionExprSyntax) -> Syntax? {
  var taken: Syntax?
  var above = closure.parent
  while let here = above, here.id != macro.id {
    if let call = here.as(FunctionCallExprSyntax.self), taken == nil || takesAClosure(call) {
      taken = Syntax(call)
    } else if taken != nil, !here.is(MemberAccessExprSyntax.self) {
      break
    }
    above = here.parent
  }
  return taken
}

private func takesAClosure(_ call: FunctionCallExprSyntax) -> Bool {
  call.trailingClosure != nil
    || call.arguments.contains { $0.expression.is(ClosureExprSyntax.self) }
}

/// What a closure is given to: its name where that is a method the closure is the first of, `filter` of
/// `rows.filter { … }`. Nil where no call takes the closure.
private func taker(of closure: Syntax) -> (method: String?, call: FunctionCallExprSyntax)? {
  var isTheFirst = true
  var above = closure.parent
  while let here = above {
    if let call = here.as(FunctionCallExprSyntax.self) {
      let method = call.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
      return (isTheFirst ? method : nil, call)
    }
    if here.is(MultipleTrailingClosureElementSyntax.self) { isTheFirst = false }
    guard
      here.is(LabeledExprSyntax.self) || here.is(LabeledExprListSyntax.self)
        || here.is(TupleExprSyntax.self) || here.is(MultipleTrailingClosureElementSyntax.self)
        || here.is(MultipleTrailingClosureElementListSyntax.self)
    else { return nil }
    above = here.parent
  }
  return nil
}

// MARK: The type of a closure

/// What the syntax tells of the type of a closure that is written: nil is what it does not tell. Whether it awaits is
/// no difference, as each closure given to an async function has an async type.
private struct WrittenType: Equatable {
  enum Returned { case truth, nothing }

  /// Those it names, or as many as the highest `$1` it says. A closure of two parameters that is given a pair has
  /// another type than one that takes the pair whole.
  let parameters: Int
  let returns: Returned?
  let `throws`: Bool?
  /// Whether its first parameter is `inout`.
  let changesWhatItIsGiven: Bool?

  /// Of a closure that an expectation makes itself.
  init(ofAnExpectations parameters: Int) {
    self.parameters = parameters
    returns = .truth
    `throws` = false
    changesWhatItIsGiven = false
  }

  init(of closure: ClosureExprSyntax) {
    let body = BodyOfAClosure(of: closure)
    parameters =
      switch closure.signature?.parameterClause {
      case .simpleInput(let names): names.count
      case .parameterClause(let clause): clause.parameters.count
      case nil: body.numberedParameters
      }
    let method = taker(of: Syntax(closure))?.method
    let asksForATruth = method.map(methodsOfAPredicate.contains) ?? false
    `throws` = closure.signature?.effectSpecifiers?.throwsClause != nil ? true : body.throws
    changesWhatItIsGiven =
      method.map(methodsOfAState.contains) ?? false ? true : asksForATruth ? false : nil
    returns = asksForATruth ? .truth : Self.returned(by: closure, body)
  }

  func mayBe(_ other: Self) -> Bool {
    func mayBe<Known: Equatable>(_ one: Known?, _ other: Known?) -> Bool {
      one == nil || other == nil || one == other
    }
    return parameters == other.parameters && mayBe(returns, other.returns)
      && mayBe(`throws`, other.throws)
      && mayBe(changesWhatItIsGiven, other.changesWhatItIsGiven)
  }

  /// A body of several statements with no `return` of a value returns nothing, but where its end is never reached, which
  /// fits any result, and but a result builder's, whose result is no truth.
  private static func returned(by closure: ClosureExprSyntax, _ body: BodyOfAClosure) -> Returned? {
    if let written = closure.signature?.returnClause?.type.trimmedDescription {
      return written == "Bool" ? .truth : ["Void", "()"].contains(written) ? .nothing : nil
    }
    if body.returned.contains(where: isATruth) { return .truth }
    if !body.returned.isEmpty { return nil }
    guard closure.statements.count == 1, let only = closure.statements.first else {
      return body.mayNeverEnd ? nil : .nothing
    }
    guard case .expr(let expression) = only.item else { return nil }
    return isATruth(expression) ? .truth : nil
  }

  private static func isATruth(_ expression: ExprSyntax) -> Bool {
    if let covered = expression.as(TryExprSyntax.self) {
      return covered.questionOrExclamationMark == nil && isATruth(covered.expression)
    }
    if let not = expression.as(PrefixOperatorExprSyntax.self) { return not.operator.text == "!" }
    if expression.is(BooleanLiteralExprSyntax.self) { return true }
    return expression.as(SequenceExprSyntax.self).map { indexOfTheTruthsOperator($0) != nil }
      ?? false
  }
}

/// What a closure's body does itself, and not a closure or a function in it.
private final class BodyOfAClosure: SyntaxVisitor {
  private(set) var numberedParameters = 0
  private(set) var called: Set<String> = []
  private(set) var returned: [ExprSyntax] = []
  /// Nil where a `do` with a `catch` may keep what is thrown.
  private(set) var `throws`: Bool? = false
  private(set) var awaits = false
  /// Whether it holds what may keep it from its end: a `throw`, a loop with no bound or a function that never returns.
  private(set) var mayNeverEnd = false

  convenience init(of closure: ClosureExprSyntax) {
    self.init(viewMode: .sourceAccurate)
    walk(closure.statements)
  }

  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: AccessorBlockSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    let name = node.calledExpression.trimmedDescription
    called.insert(name)
    if functionsThatNeverReturn.contains(name) { mayNeverEnd = true }
    return .visitChildren
  }

  override func visit(_: WhileStmtSyntax) -> SyntaxVisitorContinueKind {
    mayNeverEnd = true
    return .visitChildren
  }

  override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
    if node.tryKeyword != nil { mayThrow(node) }
    if node.awaitKeyword != nil { awaits = true }
    return .visitChildren
  }

  override func visit(_: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
    awaits = true
    return .visitChildren
  }

  override func visit(_ node: ReturnStmtSyntax) -> SyntaxVisitorContinueKind {
    if let expression = node.expression { returned.append(expression) }
    return .visitChildren
  }

  override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
    if node.questionOrExclamationMark == nil { mayThrow(node) }
    return .visitChildren
  }

  override func visit(_ node: ThrowStmtSyntax) -> SyntaxVisitorContinueKind {
    mayNeverEnd = true
    mayThrow(node)
    return .visitChildren
  }

  override func visit(_ token: TokenSyntax) -> SyntaxVisitorContinueKind {
    if case .dollarIdentifier(let name) = token.tokenKind, let number = Int(name.dropFirst()) {
      numberedParameters = max(numberedParameters, number + 1)
    }
    return .skipChildren
  }

  private func mayThrow(_ node: some SyntaxProtocol) {
    var above = node.parent
    while let here = above, !here.is(ClosureExprSyntax.self) {
      if let `do` = here.as(DoStmtSyntax.self), !`do`.catchClauses.isEmpty {
        if `throws` == false { `throws` = nil }
        return
      }
      above = here.parent
    }
    `throws` = true
  }
}

private func callsItsSecondParameter(_ closure: ClosureExprSyntax) -> Bool {
  let name: String? =
    switch closure.signature?.parameterClause {
    case .simpleInput(let names): names.last?.name.text
    case .parameterClause(let clause):
      clause.parameters.last.map { ($0.secondName ?? $0.firstName).text }
    case nil: "$1"
    }
  return name.map(BodyOfAClosure(of: closure).called.contains) ?? false
}

// MARK: The body that numbers a closure

private final class ClosuresOfEachBody: SyntaxVisitor {
  private(set) var closures: [SyntaxIdentifier: [Closure]] = [:]

  private func add(
    _ kind: KindOfClosure, _ node: some SyntaxProtocol, makes: MacroExpansionExprSyntax? = nil
  ) {
    guard let (body, macro) = place(of: Syntax(node)) else { return }
    closures[body, default: []].append(
      Closure(kind: kind, node: Syntax(node), macro: macro ?? makes))
  }

  override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
    add(.written(WrittenType(of: node)), node)
    return .visitChildren
  }

  override func visit(_ node: BinaryOperatorExprSyntax) -> SyntaxVisitorContinueKind {
    if let kind = KindOfClosure(ofOperator: node.operator.text) { add(kind, node) }
    return .visitChildren
  }

  override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
    guard let condition = conditionExpanded(node) else { return .visitChildren }
    if condition.as(MemberAccessExprSyntax.self)?.base != nil {
      add(.readingAProperty, node, makes: node)
    }
    if let sequence = condition.as(SequenceExprSyntax.self),
      indexOfTheOuterOperator(sequence) != nil
    {
      add(.comparing, node, makes: node)
    }
    return .visitChildren
  }
}

/// The body that numbers the closure `node`, and the outermost macro between the two. Nil where no other closure takes
/// its name: in the body of a function, an accessor, a `defer` or a type, which number each closure once; in a closure
/// that a macro's expansion holds whole, as that of `#expect(throws:)`; and in what a macro gives on as a hidden closure
/// of its own, a message or what stands right of a comparison.
private func place(of node: Syntax) -> (SyntaxIdentifier, MacroExpansionExprSyntax?)? {
  var macro: MacroExpansionExprSyntax?
  var here = node
  while let above = here.parent {
    if let closure = above.as(ClosureExprSyntax.self), !here.is(ClosureSignatureSyntax.self) {
      return isInAMacro(closure) ? nil : (closure.id, macro)
    }
    if let found = above.as(MacroExpansionExprSyntax.self) {
      if macrosOfAPredicate.contains(found.macroName.text)
        || found.arguments.first?.label?.text == "processExitsWith"
      {
        return nil
      }
      macro = found
    }
    if let argument = here.as(LabeledExprSyntax.self) {
      if isAMessage(argument) { return nil }
      if isAHiddenArgument(argument) { return (argument.id, macro) }
    }
    if let sequence = above.parent?.as(SequenceExprSyntax.self), above.is(ExprListSyntax.self),
      let index = sequence.elements.firstIndex(where: { $0.id == here.id })
    {
      let elements = Array(sequence.elements)
      let number = sequence.elements.distance(from: sequence.elements.startIndex, to: index)
      if isTheConditionOfAnExpectation(sequence),
        let outer = indexOfTheOuterOperator(sequence), number >= outer
      {
        return nil
      }
      if let hiding = operatorThatHides(number, of: elements) { return (hiding.id, macro) }
    }
    if let variable = above.as(VariableDeclSyntax.self) {
      if variable.modifiers.contains(where: { $0.name.text == "async" }) {
        return (variable.id, macro)
      }
    } else if isABodyOfItsOwn(above) {
      return nil
    }
    here = above
  }
  return nil
}

/// Whether closures in it are numbered apart from those around it. A `let` is no body, nor is an `#if`, which the parser
/// has for a declaration.
private func isABodyOfItsOwn(_ node: Syntax) -> Bool {
  if node.is(VariableDeclSyntax.self) || node.is(IfConfigDeclSyntax.self) { return false }
  return node.is(DeclSyntax.self) || node.is(AccessorBlockSyntax.self)
    || node.is(DeferStmtSyntax.self)
}

/// Whether a macro stands between the closure and the body around it.
private func isInAMacro(_ closure: ClosureExprSyntax) -> Bool {
  var above = closure.parent
  while let here = above {
    if here.is(MacroExpansionExprSyntax.self) { return true }
    if here.is(ClosureExprSyntax.self) { return false }
    if isABodyOfItsOwn(here) { return false }
    above = here.parent
  }
  return false
}

/// Whether it is what an expectation says when it fails, `"no row: \(rows)"`, which the macro gives on unread.
private func isAMessage(_ argument: LabeledExprSyntax) -> Bool {
  guard argument.label == nil,
    let arguments = argument.parent?.as(LabeledExprListSyntax.self),
    let macro = arguments.parent?.as(MacroExpansionExprSyntax.self)
  else { return false }
  return expectations.contains(macro.macroName.text) && arguments.first?.id != argument.id
}

/// Whether the function it is given to takes it as a hidden closure, by the function's name.
private func isAHiddenArgument(_ argument: LabeledExprSyntax) -> Bool {
  argument.parent?.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.as(
    DeclReferenceExprSyntax.self
  ).map { functionsOfHiddenArguments.contains($0.baseName.text) } ?? false
}

// MARK: Operators, which the parser leaves a sequence

/// The operator of the sequence in whose hidden closure its element `index` stands: the last `&&` or `||` before it, or
/// a `??` right before it, as each of the others binds more loosely than `??` and more tightly than those two.
private func operatorThatHides(_ index: Int, of elements: [ExprSyntax]) -> ExprSyntax? {
  func text(_ index: Int) -> String? {
    elements.indices.contains(index)
      ? elements[index].as(BinaryOperatorExprSyntax.self)?.operator.text : nil
  }
  let own = text(index)
  let fallback = own == "??" ? index - 2 : index - 1
  if own == nil || own == "??", text(fallback) == "??" { return elements[fallback] }
  if own == "||" { return nil }
  // from the element itself, as a ternary's holds what stands between its ? and its :
  for before in stride(from: index, through: 0, by: -1) {
    if elements[before].is(UnresolvedTernaryExprSyntax.self)
      || elements[before].is(AssignmentExprSyntax.self)
    {
      return nil
    }
    // the && of `a && b && c` stands left of the last one
    if text(before) == "||" || (text(before) == "&&" && own != "&&") { return elements[before] }
  }
  return nil
}

private let comparisons: Set = ["==", "!=", "===", "!==", "<", ">", "<=", ">=", "~="]

/// The place among the elements of the one operator that an expectation takes its condition apart at.
private func indexOfTheOuterOperator(_ sequence: SequenceExprSyntax) -> Int? {
  indexOfTheTruthsOperator(sequence)
    ?? sequence.elements.map { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }.firstIndex(
      of: "??")
}

/// The place of the one operator whose result is that of the sequence, a truth: nil where there is none.
private func indexOfTheTruthsOperator(_ sequence: SequenceExprSyntax) -> Int? {
  let elements = Array(sequence.elements)
  if elements.contains(where: {
    $0.is(UnresolvedTernaryExprSyntax.self) || $0.is(AssignmentExprSyntax.self)
  }) {
    return nil
  }
  let operators = elements.map { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }
  return operators.lastIndex(of: "||") ?? operators.lastIndex(of: "&&")
    ?? operators.firstIndex { $0.map(comparisons.contains) ?? false }
}

/// The condition that an expectation takes apart, without the parentheses and the `!` around it: nil where there is
/// none, as in `#expect(throws:)`, and where a `try` or an `await` stands in it, with which the macro takes it whole.
private func conditionExpanded(_ macro: MacroExpansionExprSyntax) -> ExprSyntax? {
  guard expectations.contains(macro.macroName.text), let first = macro.arguments.first,
    first.label == nil
  else { return nil }
  var condition = first.expression
  while true {
    if let tuple = condition.as(TupleExprSyntax.self), tuple.elements.count == 1,
      let only = tuple.elements.first
    {
      condition = only.expression
    } else if let not = condition.as(PrefixOperatorExprSyntax.self), not.operator.text == "!" {
      condition = not.expression
    } else {
      break
    }
  }
  let reader = CoveredCalls(viewMode: .sourceAccurate)
  reader.walk(condition)
  return reader.isCovered ? nil : condition
}

/// Whether a `try`, an `await` or an `unsafe` stands in a condition, those in its closures aside.
private final class CoveredCalls: SyntaxVisitor {
  private(set) var isCovered = false

  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: TryExprSyntax) -> SyntaxVisitorContinueKind { covered() }
  override func visit(_: AwaitExprSyntax) -> SyntaxVisitorContinueKind { covered() }
  override func visit(_: UnsafeExprSyntax) -> SyntaxVisitorContinueKind { covered() }

  private func covered() -> SyntaxVisitorContinueKind {
    isCovered = true
    return .skipChildren
  }
}

private func isTheConditionOfAnExpectation(_ sequence: SequenceExprSyntax) -> Bool {
  var above = sequence.parent
  while let here = above {
    if let macro = here.as(MacroExpansionExprSyntax.self) {
      return conditionExpanded(macro)?.id == sequence.id
    }
    guard
      here.is(LabeledExprSyntax.self) || here.is(LabeledExprListSyntax.self)
        || here.is(TupleExprSyntax.self) || here.is(PrefixOperatorExprSyntax.self)
    else { return false }
    above = here.parent
  }
  return false
}
