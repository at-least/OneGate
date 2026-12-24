import SwiftSyntax

// What the rule `closure-beside-a-macro` (ClosuresOfMacros.swift) says of the two closures it finds, and the text to
// write for them. Followed to the letter, a mend leaves what the code does and in which order as it was: a `let` before
// the macro runs always and first, so it is given only for what does so where it stands; what is guarded, or stands
// right of what may do something, becomes a function of the body, called in its place.

// MARK: What is said of one

func described(_ closure: ClosureOfABody, in macro: MacroExpansionExprSyntax? = nil) -> String {
  let expectation = macro.map { "#\($0.macroName.text)" } ?? "the macro"
  let what =
    switch closure.kind {
    case .written: "the closure"
    case .condition, .fallback:
      "what stands right of \(closure.node.trimmedDescription), which the compiler makes a closure of,"
    case .readingAProperty: "the closure that \(expectation) makes to read the property"
    case .comparing: "the closure that \(expectation) makes to compare"
    case .calling: "the closure that \(expectation) makes of the call"
    }
  guard macro != nil else { return what }
  switch closure.kind {
  case .written: return "the closure in \(expectation)"
  case .condition, .fallback: return "\(what) in \(expectation)"
  case .readingAProperty, .comparing, .calling: return what
  }
}

// MARK: The text to write

/// `number` counts the closures of the macro that are told of, so that two mends of one macro give two names.
func mendOfAClosure(
  _ closure: ClosureOfABody, number: Int, in macro: MacroExpansionExprSyntax,
  orOf other: ClosureOfABody, onLine line: Int
) -> String {
  let value: ValueWithAClosure?
  switch closure.kind {
  // the macro makes it of what the condition says, whose values it prints when it fails, so the condition stays
  case .readingAProperty, .comparing, .calling:
    return mendOfTheOther(other, onLine: line)
      + ". The macro stays as it is, as it prints the values of its condition"
  case .written:
    value = ValueWithAClosure(takingAClosure: closure.node, within: Syntax(macro))
    if value == nil { return mendOfABody(closure.node, in: macro, or: other, onLine: line) }
  case .condition, .fallback:
    value = ValueWithAClosure(ofOperator: closure.node, within: Syntax(macro))
  }
  guard let value else { return mendOfTheOther(other, onLine: line) }
  let suffix = number == 1 ? "" : "\(number)"
  if value.isRunFirst {
    return value.asALet(named: value.name + suffix, before: macro)
  }
  guard !value.mayNeedANameOfItsStatement, !value.awaits else {
    return mendOfTheOther(other, onLine: line)
  }
  let name = value.name + suffix
  return
    "write \(value.asAFunction(named: name)) on a line before the statement the macro stands in, "
    + "\(anyName), and \(name)() in the macro in place of \(value.shownInPlace): "
    + "it runs when it did, which a let before that statement does not\(value.doubtOfAFunction)"
}

private let anyName = "under any name the body does not use yet"

/// Of the closure beside the macro.
private func mendOfTheOther(_ other: ClosureOfABody, onLine line: Int) -> String {
  let value =
    switch other.kind {
    case .condition, .fallback: ValueWithAClosure(ofOperator: other.node, within: nil)
    default: ValueWithAClosure(takingAClosure: other.node, within: nil)
    }
  if value?.mayNeedANameOfItsStatement ?? false {
    return
      "write the statement of line \(line) apart first, each name it gives in a statement of its own before what "
      + "reads it (let a = …, then let b = …; an if within the if); one-gate standard --coming then says what to write"
  }
  guard let value else {
    return "write what the closure of line \(line) does as a function in the body, "
      + "\(functionOf(other.node, named: "work")), \(anyName), and give its name in that closure's place"
  }
  return
    "write \(value.asAFunction(named: "made")) on a line before the statement of line \(line), "
    + "\(anyName), and made() there in place of \(value.shownInPlace)\(value.doubtOfAFunction)"
}

/// Of a closure that no call within the macro takes, as the body of `#expect(throws:)`. One that awaits is no function
/// that Swift 6 lets `#expect` take in every body ("risks causing data races"), so the other is.
private func mendOfABody(
  _ closure: Syntax, in macro: MacroExpansionExprSyntax, or other: ClosureOfABody, onLine line: Int
) -> String {
  let ofOther = mendOfTheOther(other, onLine: line)
  if let body = closure.as(ClosureExprSyntax.self), BodyOfAClosure(of: body).awaits {
    return ofOther
  }
  let isAnExpectations = expectations.contains(macro.macroName.text)
  let label =
    closure.parent?.as(MultipleTrailingClosureElementSyntax.self)?.label.text
    ?? closure.parent?.as(LabeledExprSyntax.self)?.label?.text
    ?? (isAnExpectations ? "performing" : nil)
  let isolation = Isolation(of: closure).written
  let (name, function) =
    isAnExpectations && label == "throws"
    ? ("isExpected", "\(isolation)func isExpected(_ error: any Error) throws -> Bool { … }")
    : isAnExpectations
      ? ("work", "\(isolation)func work() throws { … }")
      : ("work", functionOf(closure, named: "work"))
  return
    "write what it does as a function in the body, \(function), \(anyName), and give #\(macro.macroName.text) the "
    + "function's name in the closure's place, \(label.map { "\($0): " } ?? "")\(name); or \(ofOther)"
}

/// The first line of a function that does what the closure does, with the closure's parameters. What the syntax does not
/// tell is a placeholder, which the compiler refuses until it is filled in.
private func functionOf(_ node: Syntax, named name: String) -> String {
  guard let closure = node.as(ClosureExprSyntax.self) else { return "func \(name)() { … }" }
  let type = WrittenType(of: closure)
  let body = BodyOfAClosure(of: closure)
  let numbered = ["first", "second", "third"]
  func parameter(_ name: String, _ type: TypeSyntax?) -> String {
    "_ \(name): \(type?.trimmedDescription ?? "<#the type of \(name)#>")"
  }
  let parameters: [String] =
    switch closure.signature?.parameterClause {
    case .simpleInput(let names):
      names.map { parameter($0.name.text, nil) }
    case .parameterClause(let clause):
      clause.parameters.map { parameter(($0.secondName ?? $0.firstName).text, $0.type) }
    case nil:
      (0..<body.numberedParameters).map {
        parameter($0 < numbered.count ? numbered[$0] : "number\($0)", nil)
      }
    }
  let result =
    closure.signature?.returnClause.map { " \($0.trimmedDescription)" }
    ?? result(type.returns)
  let effects = (body.awaits ? " async" : "") + (type.throws ?? true ? " throws" : "")
  let renamed =
    closure.signature?.parameterClause == nil && body.numberedParameters > 0
    ? " with its parameters' names for $0 and those after it" : ""
  return
    "\(Isolation(of: node).written)func \(name)(\(parameters.joined(separator: ", ")))\(effects)\(result) { … }\(renamed)"
}

private func result(_ returns: WrittenType.Returned?) -> String {
  switch returns {
  case .truth: " -> Bool"
  case .nothing: ""
  case .another, nil: " -> <#the type of its result#>"
  }
}

// MARK: What holds a closure

/// A part of a statement that a closure stands in and that has a value: a call, or some operands of a sequence.
private struct ValueWithAClosure {
  /// The first and the last node of it, one but for the operands of a sequence.
  let first: Syntax
  let last: Syntax
  /// What it is looked for in: a macro or, for a closure beside one, its statement.
  let around: Syntax?
  /// The type of its value, or a placeholder.
  let type: String
  let name: String
  /// Those of `try`, `await` and `unsafe` that are to stand before it wherever it is written, in the order Swift has them.
  let effects: [String]
  /// Whether a `try?` or a `try!` around the macro keeps what it may throw.
  let isKeptFromThrowing: Bool
  /// What the syntax leaves to the compiler of `effects`, as a sentence's end.
  let doubt: String

  var awaits: Bool { effects.contains("await") }

  /// The call that takes the closure, or the last of a chain of such calls: `rows.filter { … }.map { … }`.
  init?(takingAClosure closure: Syntax, within around: Syntax?) {
    var taken: FunctionCallExprSyntax?
    var above = closure.parent
    while let here = above, here.id != around?.id, !here.is(CodeBlockItemSyntax.self),
      !here.is(ClosureExprSyntax.self)
    {
      if let call = here.as(FunctionCallExprSyntax.self), taken == nil || takesAClosure(call) {
        taken = call
      } else if taken != nil, !here.is(MemberAccessExprSyntax.self) {
        break
      }
      above = here.parent
    }
    guard let taken else { return nil }
    let method = taken.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
    let written = closure.as(ClosureExprSyntax.self)
    self.init(
      from: Syntax(taken), to: Syntax(taken), within: around, name: "found",
      type: method.map(["allSatisfy", "contains"].contains) ?? false
        ? WhatMayRun(from: Syntax(taken.calledExpression), to: Syntax(taken.calledExpression))
          .chains ? "Bool?" : "Bool" : nil,
      ofTheClosure: written.map { closure in
        let body = BodyOfAClosure(of: closure)
        return (body.throws ?? false ? ["try"] : []) + (body.awaits ? ["await"] : [])
      } ?? [])
  }

  /// The operands of the operator, up to those of one that binds more loosely.
  init?(ofOperator node: Syntax, within around: Syntax?) {
    guard let text = node.as(BinaryOperatorExprSyntax.self)?.operator.text,
      let sequence = node.parent?.parent?.as(SequenceExprSyntax.self)
    else { return nil }
    let elements = Array(sequence.elements)
    func bindsMoreLoosely(_ element: ExprSyntax) -> Bool {
      if element.is(UnresolvedTernaryExprSyntax.self) || isAnAssignment(element) { return true }
      guard let other = element.as(BinaryOperatorExprSyntax.self)?.operator.text else {
        return false
      }
      return switch text {
      case "??": comparisons.contains(other) || other == "&&" || other == "||"
      case "&&": other == "||"
      default: false
      }
    }
    guard let place = elements.firstIndex(where: { $0.id == node.id }) else { return nil }
    let start = elements[..<place].lastIndex(where: bindsMoreLoosely).map { $0 + 1 } ?? 0
    let end = elements[place...].firstIndex(where: bindsMoreLoosely) ?? elements.count
    self.init(
      from: Syntax(elements[start]), to: Syntax(elements[end - 1]), within: around, name: "value",
      type: text == "??" ? nil : "Bool", ofTheClosure: [])
  }

  /// `ofTheClosure` are the effects of the closure's body, which the call that takes it has too where one covers it: a
  /// `Task { try … }` has none.
  private init(
    from first: Syntax, to last: Syntax, within around: Syntax?, name: String, type: String?,
    ofTheClosure: [String]
  ) {
    var (first, last, type) = (first, last, type)
    var coverings: [Covering] = []
    var isKept = false
    var isOutside = false
    var above = first.parent
    while let here = above, !here.is(CodeBlockItemSyntax.self), !here.is(ClosureExprSyntax.self) {
      if here.id == around?.id {
        isOutside = true
      } else if here.as(TryExprSyntax.self)?.questionOrExclamationMark != nil {
        if isOutside {
          isKept = true
        } else {
          // what is thrown is kept there, so it is taken with it
          (first, last, type, coverings) = (here, here, nil, [])
        }
      } else if let covering = Covering(here, isOutside: isOutside) {
        coverings.append(covering)
      }
      above = here.parent
    }
    self.first = first
    self.last = last
    self.around = around
    self.type = type ?? "<#the type of its result#>"
    self.name = name
    let own = WhatMayRun(from: first, to: last)
    let isTakenWithItsTry = first.is(TryExprSyntax.self)
    isKeptFromThrowing = isKept && (own.callsTheUnknown || ofTheClosure.contains("try"))
    let isARequire = around?.as(MacroExpansionExprSyntax.self)?.macroName.text == "require"
    var (effects, needless, missing): ([String], [String], [String]) = ([], [], [])
    for word in ["try", "await", "unsafe"] {
      let covering = coverings.filter { $0.word == word }
      guard !covering.isEmpty, !(isTakenWithItsTry && word == "try") else { continue }
      if ofTheClosure.contains(word) {
        effects.append(word)
        continue
      }
      guard own.callsTheUnknown || (word != "try" && own.reads) else { continue }
      if word == "try", isARequire, covering.allSatisfy(\.isOutside) {
        // it is the macro's own, so nothing says that the call throws
        missing.append(word)
        continue
      }
      effects.append(word)
      let isAnothersToo = covering.contains {
        let others = WhatMayRun(
          from: $0.covered, to: $0.covered, aside: first.position..<last.endPosition)
        return others.calls || (word != "try" && others.reads)
      }
      if isAnothersToo { needless.append(word) }
    }
    self.effects = effects
    func words(_ words: [String]) -> String { words.joined(separator: " or ") }
    doubt =
      (needless.isEmpty
        ? ""
        : ". Without its \(words(needless)) where the compiler says that nothing in it needs one")
      + (missing.isEmpty
        ? "" : ". With \(words(missing)) before its value where the compiler says that it throws")
  }

  /// As it is written, over its lines.
  var text: String {
    guard first.id != last.id, let whole = first.parent else { return first.trimmedDescription }
    let start = first.positionAfterSkippingLeadingTrivia.utf8Offset - whole.position.utf8Offset
    let end = last.endPositionBeforeTrailingTrivia.utf8Offset - whole.position.utf8Offset
    return String(decoding: whole.syntaxTextBytes[start..<end], as: UTF8.self)
  }

  private var written: String { (effects + [text]).joined(separator: " ") }

  /// Named by itself where it is short, as it stands in the text of the function already.
  var shownInPlace: String { text.contains("\n") || text.count > 60 ? "it" : text }

  func asAFunction(named name: String) -> String {
    let isolation = Isolation(of: first).written
    let marks = (awaits ? " async" : "") + (effects.contains("try") ? " throws" : "")
    return "\(isolation)func \(name)()\(marks) -> \(type) { \(written) }"
  }

  var doubtOfAFunction: String {
    doubt
      + (Isolation(of: first).isAPrograms
        ? ". Without its @MainActor where the program is built in the language mode of Swift 5"
        : "")
  }

  func asALet(named name: String, before macro: MacroExpansionExprSyntax) -> String {
    let (superfluous, isLeft) = effectsLeft(beside: macro)
    let before =
      "write let \(name) = \(written) on a line before the statement the macro stands in, \(anyName), and "
    let after =
      (isLeft ? ", without the try, await or unsafe there that then covers nothing" : "") + doubt
    let whole = macro.trimmedDescription
    guard !whole.contains("\n"), whole.count <= 200 else {
      return before + "\(name) in the macro in its place"
        + (superfluous.isEmpty
          ? "" : ", without its \(superfluous.map(\.text).joined(separator: " and "))")
        + after
    }
    let origin = macro.positionAfterSkippingLeadingTrivia.utf8Offset
    var bytes = Array(whole.utf8)
    let start = first.positionAfterSkippingLeadingTrivia.utf8Offset - origin
    let end = last.endPositionBeforeTrailingTrivia.utf8Offset - origin
    bytes.replaceSubrange(start..<end, with: Array(name.utf8))
    // from the last to the first, as each stands left of what was written before
    for keyword in superfluous {
      let start = keyword.positionAfterSkippingLeadingTrivia.utf8Offset - origin
      bytes.removeSubrange(start..<(keyword.endPosition.utf8Offset - origin))
    }
    return before + "in the macro that name: \(String(decoding: bytes, as: UTF8.self))" + after
  }

  /// The `try`, `await` and `unsafe` in the macro that cover nothing else that needs them, from the innermost, and
  /// whether one is left, there or around the macro, of which the syntax does not tell.
  private func effectsLeft(
    beside macro: MacroExpansionExprSyntax
  ) -> (superfluous: [TokenSyntax], isLeft: Bool) {
    var superfluous: [TokenSyntax] = []
    var isLeft = false
    var isOutside = false
    var above = first.parent
    while let here = above, !here.is(CodeBlockItemSyntax.self), !here.is(ClosureExprSyntax.self) {
      if here.id == macro.id { isOutside = true }
      if let covering = Covering(here, isOutside: isOutside) {
        let isTry = covering.word == "try"
        let others = WhatMayRun(
          from: covering.covered, to: covering.covered, aside: first.position..<last.endPosition)
        if isOutside {
          if !(isTry && macro.macroName.text == "require") { isLeft = true }
        } else if others.calls || (!isTry && others.reads) {
          isLeft = true
        } else {
          superfluous.append(covering.keyword)
        }
      }
      above = here.parent
    }
    return (superfluous, isLeft)
  }

  // MARK: When it runs

  /// Whether its statement runs it whatever else it says, and before anything that may do something.
  var isRunFirst: Bool {
    if isKeptFromThrowing || mayNeedANameOfItsStatement { return false }
    var here = first
    while let above = here.parent, !here.is(CodeBlockItemSyntax.self) {
      if mayPassOver(here, in: above) { return false }
      for sibling in above.children(viewMode: .sourceAccurate) {
        if sibling.id == here.id { break }
        let before = WhatMayRun(from: sibling, to: sibling)
        if before.calls || before.guards { return false }
      }
      here = above
    }
    return true
  }

  private func mayPassOver(_ part: Syntax, in whole: Syntax) -> Bool {
    if let chosen = whole.as(IfExprSyntax.self) { return chosen.elseBody?.id == part.id }
    if let variable = whole.as(VariableDeclSyntax.self) {
      return variable.modifiers.contains { ["async", "lazy"].contains($0.name.text) }
    }
    if let argument = part.as(LabeledExprSyntax.self), isAHiddenArgument(argument) { return true }
    if let conditions = whole.as(ConditionElementListSyntax.self) {
      return conditions.first?.id != part.id
    }
    return whole.is(UnresolvedTernaryExprSyntax.self) || whole.is(WhileStmtSyntax.self)
      || whole.is(RepeatStmtSyntax.self) || whole.is(WhereClauseSyntax.self)
  }

  /// Whether it stands where its own statement has given names that a function before the statement does not know:
  /// `if let row = rows.first, #require(…)`, `let a = 1, b = #require(…)`, a `where`.
  var mayNeedANameOfItsStatement: Bool {
    var here = first
    while let above = here.parent, !here.is(CodeBlockItemSyntax.self) {
      if above.is(WhereClauseSyntax.self) { return true }
      if let bindings = above.as(PatternBindingListSyntax.self), bindings.first?.id != here.id {
        return true
      }
      if let conditions = above.as(ConditionElementListSyntax.self),
        conditions.prefix(while: { $0.id != here.id }).contains(where: {
          !$0.condition.is(ExprSyntax.self)
        })
      {
        return true
      }
      if let chosen = above.as(IfExprSyntax.self), chosen.elseBody?.id == here.id { return true }
      here = above
    }
    return false
  }
}

/// A `try`, an `await` or an `unsafe`, and what it covers.
private struct Covering {
  let keyword: TokenSyntax
  let covered: Syntax
  /// Whether it stands around the macro, and not in it.
  let isOutside: Bool

  var word: String { keyword.text }

  init?(_ node: Syntax, isOutside: Bool) {
    if let node = node.as(TryExprSyntax.self), node.questionOrExclamationMark == nil {
      (keyword, covered) = (node.tryKeyword, Syntax(node.expression))
    } else if let node = node.as(AwaitExprSyntax.self) {
      (keyword, covered) = (node.awaitKeyword, Syntax(node.expression))
    } else if let node = node.as(UnsafeExprSyntax.self) {
      (keyword, covered) = (node.unsafeKeyword, Syntax(node.expression))
    } else {
      return nil
    }
    self.isOutside = isOutside
  }
}

/// The global actor that what stands in a body runs on, as a closure there takes it over and a function there does not.
/// Nothing is written for an `actor`'s own, which a function takes over with its `self`.
private struct Isolation {
  /// `@MainActor ` before a function's `func`, or nothing.
  let written: String
  /// Whether it is that of the statements of a program, which Swift 5's language mode gives none.
  let isAPrograms: Bool

  init(of node: Syntax) {
    var above = node.parent
    var isInAClosure = false
    var isInAVariable = false
    while let here = above {
      if let closure = here.as(ClosureExprSyntax.self) {
        isInAClosure = true
        if let actor = Self.actor(in: closure.signature?.attributes) {
          self.init(written: actor)
          return
        }
        if taker(of: here)?.call.calledExpression.trimmedDescription == "Task.detached" {
          self.init(written: "")
          return
        }
      } else if let declaration = here.asProtocol((any WithAttributesSyntax).self),
        here.is(DeclSyntax.self)
      {
        let modifiers = here.asProtocol((any WithModifiersSyntax).self)?.modifiers
        let isApart = modifiers?.contains { $0.name.text == "nonisolated" } ?? false
        let actor = isApart ? nil : Self.actor(in: declaration.attributes)
        isInAVariable = isInAVariable || here.is(VariableDeclSyntax.self)
        // what a type or a function of the file does not say, nothing around it says for it
        let isTheLast =
          here.asProtocol((any DeclGroupSyntax).self) != nil
          || (here.is(FunctionDeclSyntax.self)
            && !(here.parent?.is(MemberBlockItemSyntax.self) ?? false))
        if actor != nil || isApart || isTheLast {
          self.init(written: actor ?? "")
          return
        }
      }
      above = here.parent
    }
    // a closure that gives a variable of the file its value is a program's or a library's
    let isAPrograms = !(isInAClosure && isInAVariable)
    self.init(written: isAPrograms ? "@MainActor " : "", isAPrograms: isAPrograms)
  }

  private init(written: String, isAPrograms: Bool = false) {
    self.written = written
    self.isAPrograms = isAPrograms
  }

  private static func actor(in attributes: AttributeListSyntax?) -> String? {
    attributes?.lazy.compactMap { $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription }
      .first { $0.hasSuffix("Actor") }.map { "@\($0) " }
  }
}

private func takesAClosure(_ call: FunctionCallExprSyntax) -> Bool {
  call.trailingClosure != nil
    || call.arguments.contains { $0.expression.is(ClosureExprSyntax.self) }
}

/// What some nodes that stand side by side do when they are run, what stands in their closures aside.
private final class WhatMayRun: SyntaxVisitor {
  private(set) var calls = false
  /// Whether they call what is not known to throw nothing and await nothing of its own.
  private(set) var callsTheUnknown = false
  /// Whether they read a member, which may be an actor's.
  private(set) var reads = false
  /// Whether what stands right of them may be passed over.
  private(set) var guards = false
  /// Whether a `?.` among them makes the value an optional.
  private(set) var chains = false

  /// What is passed over among them.
  private let aside: Range<AbsolutePosition>?

  init(from first: Syntax, to last: Syntax, aside: Range<AbsolutePosition>? = nil) {
    self.aside = aside
    super.init(viewMode: .sourceAccurate)
    guard first.id != last.id, let whole = first.parent else {
      walk(first)
      return
    }
    for node in whole.children(viewMode: .sourceAccurate)
    where node.position >= first.position && node.position <= last.position {
      walk(node)
    }
  }

  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

  private func isPassedOver(_ node: some SyntaxProtocol) -> Bool {
    aside.map { $0.lowerBound <= node.position && node.endPosition <= $0.upperBound } ?? false
  }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    if isPassedOver(node) { return .skipChildren }
    calls = true
    guard let method = node.calledExpression.as(MemberAccessExprSyntax.self),
      methodsThatRethrow.contains(method.declName.baseName.text)
    else { return called(node) }
    if let base = method.base { walk(base) }
    walk(node.arguments)
    return .skipChildren
  }

  override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
    // the macro that what is passed over stands in is what is asked about
    if let aside, node.position <= aside.lowerBound, aside.upperBound <= node.endPosition {
      return .visitChildren
    }
    return called(node)
  }
  override func visit(_ node: SubscriptCallExprSyntax) -> SyntaxVisitorContinueKind { called(node) }
  override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind { called(node) }
  override func visit(_ node: AwaitExprSyntax) -> SyntaxVisitorContinueKind { called(node) }

  private func called(_ node: some SyntaxProtocol) -> SyntaxVisitorContinueKind {
    if isPassedOver(node) { return .skipChildren }
    calls = true
    callsTheUnknown = true
    return .visitChildren
  }

  override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
    // a member of what is passed over begins where that does
    if !(aside?.contains(node.position) ?? false) { reads = true }
    return .visitChildren
  }

  override func visit(_: OptionalChainingExprSyntax) -> SyntaxVisitorContinueKind {
    (guards, chains) = (true, true)
    return .visitChildren
  }

  override func visit(_: UnresolvedTernaryExprSyntax) -> SyntaxVisitorContinueKind {
    guards = true
    return .visitChildren
  }

  override func visit(_ node: BinaryOperatorExprSyntax) -> SyntaxVisitorContinueKind {
    if KindOfClosure(ofOperator: node.operator.text) != nil { guards = true }
    return .skipChildren
  }
}
