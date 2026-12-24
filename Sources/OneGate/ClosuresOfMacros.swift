import SwiftSyntax

// Swift before 6.5 numbers a closure by its place among those of the body it stands in, and its name holds that body, the
// number and the type, but neither what it captures nor what it does. In the body of a closure, and in what stands at the
// top level of a program's file, it numbers what a macro's expansion holds from anew: from 0, or from as many as the body
// declares of one name (a parameter, a `let`, the hidden variable of a `for`). The first that is compiled under a name is
// then run for both, with no warning; where the two differ in how they are called or in what they capture, the compiler
// stops with "function type mismatch" instead.
// https://github.com/swiftlang/swift/issues/93626 and https://github.com/swiftlang/swift/issues/92690 tell of it, the
// second in Swift 6.2.4 and 6.3.3 too. Its mend is on the branch of 6.5 and not in 6.4.4. What is found here is what
// trials with 6.4.3 made go wrong. theRuleStaysWhileThisSwiftMistakesAMacrosClosure (Tests/OneGateAcceptance) looks
// whether this machine's Swift still has the fault, and says what is to be done where it has it no more.

/// What the compiler makes a closure of, by what the syntax tells of its type.
enum KindOfClosure: Equatable {
  case written(WrittenType)
  /// What stands right of `&&` or `||`, which is run only where the left does not decide.
  case condition
  /// What stands right of `??`.
  case fallback
  /// The `{ $0.isEmpty }` that `#expect(rows.isEmpty)` is expanded to.
  case readingAProperty
  /// The `{ $0 == $1() }` that `#expect(a == b)` is expanded to.
  case comparing
  /// The `{ $0.hasPrefix($1) }` that `#expect(name.hasPrefix("a"))` is expanded to, of as many parameters as the call has
  /// arguments and one for what stands before the dot.
  case calling(parameters: Int, givenAFunction: Bool)

  init?(ofOperator text: String) {
    switch text {
    case "&&", "||": self = .condition
    case "??": self = .fallback
    default: return nil
    }
  }
}

struct ClosureOfABody {
  let kind: KindOfClosure
  let node: Syntax
  /// The outermost macro of the same body whose argument it stands in, or which makes it.
  let macro: MacroExpansionExprSyntax?
}

/// The methods of the standard library that ask their closure for a truth. A method of one's own by one of these names is
/// taken for the library's, as nothing in the syntax tells whose it is.
private let methodsOfAPredicate: Set = [
  "allSatisfy", "contains", "count", "drop", "elementsEqual", "filter", "first", "firstIndex",
  "last", "lastIndex", "lexicographicallyPrecedes", "max", "min", "partition", "prefix",
  "removeAll", "sort", "sorted", "split", "starts",
]

/// Those that may throw what their closure throws. A closure given to one is called otherwise
/// than the one a macro makes to read a property, so of two under one name the compiler refuses the second, and nothing
/// runs in another's place.
let methodsThatRethrow = methodsOfAPredicate.union([
  "compactMap", "flatMap", "forEach", "map", "mapValues", "reduce",
])

/// Those that give their closure a state it may change, by a parameter that is `inout`.
private let methodsOfAState: Set = ["withLock", "withLockUnchecked"]

/// Those of the standard library that take each argument as a hidden closure.
private let functionsOfHiddenArguments: Set = [
  "assert", "assertionFailure", "fatalError", "precondition", "preconditionFailure",
]

/// Those that keep their closure to run it later, on whatever they are called.
private let functionsThatKeepTheirClosure: Set = [
  "Task", "addTask", "addTaskUnlessCancelled", "detached",
]

/// Those that never return, so that a body with one may have any result.
private let functionsThatNeverReturn: Set = [
  "_exit", "abort", "exit", "fatalError", "preconditionFailure",
]

/// Those whose expansion holds what is written in them in a closure of a type that nobody writes.
private let macrosOfAPredicate: Set = ["Predicate", "Expression"]

let expectations: Set = ["expect", "require"]

/// What the rule `closure-beside-a-macro` finds in a file: each closure in a macro, or made by one, beside which, in the
/// body of the same closure or at the top level of the same program, one stands that may be of the same type.
func closuresBesideAMacro(
  in tree: SourceFileSyntax, of file: String, converter: SourceLocationConverter
) -> [(line: Int, what: String, fix: String)] {
  let reader = ClosuresOfEachBody(of: tree, file: file)
  reader.walk(tree)
  func line(_ node: some SyntaxProtocol) -> Int {
    converter.location(for: node.positionAfterSkippingLeadingTrivia).line
  }
  let found = reader.closures.flatMap { body, closures in
    let beside = closures.filter { $0.macro == nil }
    let ofMacros = Dictionary(grouping: closures.filter { $0.macro != nil }) { $0.macro?.id }
    let place = body == tree.id ? "at the top level of one program" : "in one closure's body"
    return ofMacros.values.flatMap { held -> [(line: Int, what: String, fix: String)] in
      var mends: [String] = []
      return held.sorted { $0.node.position < $1.node.position }.compactMap { one in
        guard let macro = one.macro,
          let other = beside.first(where: {
            mayBeOfOneType(one, $0) && mayBeOfOneBuild(one.node, $0.node)
          })
        else { return nil }
        func mend(number: Int) -> String {
          mendOfAClosure(one, number: number, in: macro, orOf: other, onLine: line(other.node))
        }
        // one let takes both closures of rows.map { … }.filter { … }
        guard !mends.contains(mend(number: 1)) else { return nil }
        mends.append(mend(number: 1))
        return (
          line(macro),
          "\(described(one, in: macro)) and \(described(other)) of line \(line(other.node)) stand \(place): "
            + "where their types are the same, which the syntax does not tell, Swift before 6.5 may compile both under "
            + "one name, and one's code is run in place of the other's with no warning",
          mend(number: mends.count)
        )
      }
    }
  }
  return found.sorted { ($0.line, $0.what) < ($1.line, $1.what) }
}

private func mayBeOfOneType(_ ofMacro: ClosureOfABody, _ other: ClosureOfABody) -> Bool {
  if case .written(let one) = ofMacro.kind, case .written(let other) = other.kind {
    return one.mayBe(other)
  }
  guard case .written(let type) = other.kind, let closure = other.node.as(ClosureExprSyntax.self)
  else { return ofMacro.kind == other.kind }
  switch ofMacro.kind {
  case .readingAProperty:
    return type.mayBe(WrittenType(ofAnExpectations: 1))
      && !(taker(of: other.node)?.method.map(methodsThatRethrow.contains) ?? false)
  case .comparing:
    return type.mayBe(WrittenType(ofAnExpectations: 2)) && callsItsSecondParameter(closure)
  case .calling(let parameters, let givenAFunction):
    return type.mayBe(WrittenType(ofAnExpectations: parameters))
      && !returnsWhatItIsGiven(closure)
      && (!givenAFunction || callsItsSecondParameter(closure))
  case .written, .condition, .fallback: return false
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

// MARK: What takes a closure

/// What a closure is given to: its name where that is a method the closure is the first of, `filter` of
/// `rows.filter { … }`. Nil where no call takes the closure.
func taker(of closure: Syntax) -> (method: String?, call: FunctionCallExprSyntax)? {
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
struct WrittenType: Equatable {
  enum Returned { case truth, nothing, another }

  /// Those it names, or as many as the highest `$1` it says. A closure of two parameters that is given a pair has
  /// another type than one that takes the pair whole.
  let parameters: Int
  let returns: Returned?
  let `throws`: Bool?
  /// Whether its first parameter is `inout`.
  let changesWhatItIsGiven: Bool?
  /// Whether it may be run after the function it is given to returns.
  let escapes: Bool?
  /// The types of its parameters where each is written as one name.
  let namesOfTypes: [String]?

  /// Of a closure that an expectation makes itself.
  init(ofAnExpectations parameters: Int) {
    self.parameters = parameters
    returns = .truth
    `throws` = false
    changesWhatItIsGiven = false
    escapes = false
    namesOfTypes = nil
  }

  init(of closure: ClosureExprSyntax) {
    let body = BodyOfAClosure(of: closure)
    parameters =
      switch closure.signature?.parameterClause {
      case .simpleInput(let names): names.count
      case .parameterClause(let clause): clause.parameters.count
      case nil: body.numberedParameters
      }
    let taker = taker(of: Syntax(closure))
    let method = taker?.method
    let asksForATruth = method.map(methodsOfAPredicate.contains) ?? false
    `throws` = closure.signature?.effectSpecifiers?.throwsClause != nil ? true : body.throws
    let isGivenAState =
      method.map(methodsOfAState.contains) ?? false
      || (method == "reduce" && taker?.call.arguments.first?.label?.text == "into")
    changesWhatItIsGiven = isGivenAState ? true : asksForATruth ? false : nil
    returns = asksForATruth ? .truth : Self.returned(by: closure, body)
    escapes = Self.escapes(closure, givenTo: taker)
    namesOfTypes = Self.namesOfTypes(of: closure)
  }

  /// A closure that no call takes, but a variable, an array or a ternary, is one that may be run later.
  private static func escapes(
    _ closure: ClosureExprSyntax, givenTo taker: (method: String?, call: FunctionCallExprSyntax)?
  ) -> Bool? {
    guard let taker else {
      guard let macro = macro(thatTakes: closure) else { return true }
      return expectations.contains(macro.macroName.text) ? false : nil
    }
    let name =
      taker.method ?? taker.call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
    guard let name else { return nil }
    if functionsThatKeepTheirClosure.contains(name) { return true }
    return taker.method != nil && methodsThatRethrow.union(methodsOfAState).contains(name)
      ? false : nil
  }

  private static func macro(thatTakes closure: ClosureExprSyntax) -> MacroExpansionExprSyntax? {
    var above = closure.parent
    while let here = above {
      if let macro = here.as(MacroExpansionExprSyntax.self) { return macro }
      guard
        here.is(LabeledExprSyntax.self) || here.is(LabeledExprListSyntax.self)
          || here.is(MultipleTrailingClosureElementSyntax.self)
          || here.is(MultipleTrailingClosureElementListSyntax.self)
      else { return nil }
      above = here.parent
    }
    return nil
  }

  private static func namesOfTypes(of closure: ClosureExprSyntax) -> [String]? {
    guard case .parameterClause(let clause)? = closure.signature?.parameterClause else {
      return nil
    }
    let names = clause.parameters.map { parameter -> String? in
      guard let name = parameter.type?.as(IdentifierTypeSyntax.self),
        name.genericArgumentClause == nil
      else { return nil }
      return name.name.text
    }
    return names.contains(nil) ? nil : names.compactMap(\.self)
  }

  func mayBe(_ other: Self) -> Bool {
    func mayBe<Known: Equatable>(_ one: Known?, _ other: Known?) -> Bool {
      one == nil || other == nil || one == other
    }
    return parameters == other.parameters && mayBe(returns, other.returns)
      && mayBe(`throws`, other.throws)
      && mayBe(changesWhatItIsGiven, other.changesWhatItIsGiven)
      && mayBe(escapes, other.escapes) && mayBe(namesOfTypes, other.namesOfTypes)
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
    return isATruth(expression) ? .truth : resultOfItsOperators(expression)
  }

  /// `{ $0 += $1 }` returns nothing and `{ $0 + $1 }` no truth.
  private static func resultOfItsOperators(_ expression: ExprSyntax) -> Returned? {
    guard let sequence = expression.as(SequenceExprSyntax.self) else { return nil }
    let elements = Array(sequence.elements)
    if elements.contains(where: isAnAssignment) { return .nothing }
    let operators = stride(from: 1, to: elements.count, by: 2).map {
      elements[$0].as(BinaryOperatorExprSyntax.self)?.operator.text ?? ""
    }
    return operators.allSatisfy(["+", "-", "*", "/", "%"].contains) ? .another : nil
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
final class BodyOfAClosure: SyntaxVisitor {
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
  override func visit(_: InitializerDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: DeinitializerDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: AccessorBlockSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    called.insert(node.calledExpression.trimmedDescription)
    if let name = functionOfTheSystem(called: node), functionsThatNeverReturn.contains(name) {
      mayNeverEnd = true
    }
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

/// Whether it is `{ $1 }` or `{ old, _ in old }`, as those that say which of two values is kept.
private func returnsWhatItIsGiven(_ closure: ClosureExprSyntax) -> Bool {
  guard closure.statements.count == 1,
    let only = closure.statements.first?.item.as(DeclReferenceExprSyntax.self)?.baseName.text
  else { return false }
  let names: [String] =
    switch closure.signature?.parameterClause {
    case .simpleInput(let names): names.map(\.name.text)
    case .parameterClause(let clause):
      clause.parameters.map { ($0.secondName ?? $0.firstName).text }
    case nil: ["$0", "$1", "$2", "$3", "$4"]
    }
  return names.contains(only)
}

// MARK: The body that numbers a closure

private final class ClosuresOfEachBody: SyntaxVisitor {
  private(set) var closures: [SyntaxIdentifier: [ClosureOfABody]] = [:]
  /// Where the file is a program's, what stands at its top level is a body too, and the macros' closures there are
  /// numbered from anew as in a closure's.
  private let isAProgram: Bool

  /// A main.swift is one, and a file with a statement at its top level, as a script. A macro there may make a declaration.
  init(of tree: SourceFileSyntax, file: String) {
    isAProgram =
      file.split(separator: "/").last == "main.swift"
      || itemsOfTheFile(tree.statements).contains {
        $0.is(StmtSyntax.self)
          || ($0.is(ExprSyntax.self) && !$0.is(MacroExpansionExprSyntax.self))
      }
    super.init(viewMode: .sourceAccurate)
  }

  private func add(
    _ kind: KindOfClosure, _ node: some SyntaxProtocol, makes: MacroExpansionExprSyntax? = nil
  ) {
    guard let (body, macro) = place(of: Syntax(node), isInAProgram: isAProgram) else { return }
    closures[body, default: []].append(
      ClosureOfABody(kind: kind, node: Syntax(node), macro: macro ?? makes))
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
    if let call = condition.as(FunctionCallExprSyntax.self), let kind = KindOfClosure(ofCall: call)
    {
      add(kind, node, makes: node)
    }
    return .visitChildren
  }
}

extension KindOfClosure {
  /// Nil where the macro takes the call whole, as it does one with a trailing closure or with a `&`; and of a call whose
  /// closure met no other in any trial: one of no argument or of more than four, which the compiler refuses beside
  /// another of its type, and one with nothing before a dot, whose first parameter is `()`.
  fileprivate init?(ofCall call: FunctionCallExprSyntax) {
    guard let method = call.calledExpression.as(MemberAccessExprSyntax.self), method.base != nil,
      call.trailingClosure == nil, (1...4).contains(call.arguments.count),
      !call.arguments.contains(where: { $0.expression.is(InOutExprSyntax.self) })
    else { return nil }
    self = .calling(
      parameters: 1 + call.arguments.count,
      givenAFunction: method.declName.baseName.text == "allSatisfy"
        || call.arguments.contains {
          $0.expression.is(ClosureExprSyntax.self)
            || ["where", "by"].contains($0.label?.text)
        })
  }
}

/// The body that numbers the closure `node`, and the outermost macro between the two. Nil where no other closure takes
/// its name: in the body of a function, an accessor, a `defer` or a type, which number each closure once; in a closure
/// that a macro's expansion holds whole, as that of `#expect(throws:)`; and in what a macro gives on as a hidden closure
/// of its own, a message or what stands right of a comparison.
private func place(
  of node: Syntax, isInAProgram: Bool
) -> (SyntaxIdentifier, MacroExpansionExprSyntax?)? {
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
  return isInAProgram ? (here.id, macro) : nil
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
func isAHiddenArgument(_ argument: LabeledExprSyntax) -> Bool {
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

let comparisons: Set = ["==", "!=", "===", "!==", "<", ">", "<=", ">=", "~="]

/// `=`, or one as `+=`.
func isAnAssignment(_ element: ExprSyntax) -> Bool {
  guard let text = element.as(BinaryOperatorExprSyntax.self)?.operator.text else {
    return element.is(AssignmentExprSyntax.self)
  }
  return text.hasSuffix("=") && !comparisons.contains(text)
}

/// The place among the elements of the one operator that an expectation takes its condition apart at.
private func indexOfTheOuterOperator(_ sequence: SequenceExprSyntax) -> Int? {
  indexOfTheTruthsOperator(sequence)
    ?? sequence.elements.map { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }.firstIndex(
      of: "??")
}

/// The place of the one operator whose result is that of the sequence, a truth: nil where there is none.
private func indexOfTheTruthsOperator(_ sequence: SequenceExprSyntax) -> Int? {
  let elements = Array(sequence.elements)
  if elements.contains(where: { $0.is(UnresolvedTernaryExprSyntax.self) || isAnAssignment($0) }) {
    return nil
  }
  let operators = elements.map { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }
  return operators.lastIndex(of: "||") ?? operators.lastIndex(of: "&&")
    ?? operators.firstIndex { $0.map(comparisons.contains) ?? false }
}

/// The condition that an expectation takes apart, without the parentheses and the `!` around it: nil where there is
/// none, as in `#expect(throws:)`, and where a `try`, an `await` or an `unsafe` stands in it or around the macro, with
/// which the macro takes it whole. The `try` around a `#require` is the macro's own and counts for nothing.
private func conditionExpanded(_ macro: MacroExpansionExprSyntax) -> ExprSyntax? {
  guard expectations.contains(macro.macroName.text), let first = macro.arguments.first,
    first.label == nil, !isCovered(macro)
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

private func isCovered(_ macro: MacroExpansionExprSyntax) -> Bool {
  var above = macro.parent
  while let here = above, !here.is(ClosureExprSyntax.self) {
    if here.is(DeclSyntax.self), !here.is(VariableDeclSyntax.self) { return false }
    if here.is(AwaitExprSyntax.self) || here.is(UnsafeExprSyntax.self) { return true }
    if here.is(TryExprSyntax.self), macro.macroName.text != "require" { return true }
    above = here.parent
  }
  return false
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
