import SwiftParser
import SwiftSyntax

/// A call that stops the program: `fatalError`, `precondition` or `preconditionFailure`, with `Swift.` before it or not, by
/// the arguments that Swift's own takes (`isGivenAsSwifts`): a function of the repository's own may have the name.
///
/// The rule `stop-says-why` wants each to be a `fatalError` with its reason, as a release build prints the message of no
/// other: with Swift 6.4.3 on Linux, a program built by `swiftc -O stop.swift -o stop` printed `Fatal error: said` for
/// `fatalError("said")`, and for `precondition(a == b, "said")` and `preconditionFailure("said")` ended by the same signal
/// and printed nothing. Built by `swiftc -Onone` it printed all three. `assert` and `assertionFailure` stop no release
/// build, and are the rule `no-assert`'s, which reads them as a `Stop` too, as its mend is the same.
struct Stop {
  /// The function, without `Swift.`.
  let function: String
  /// Whether what it is written as can take its place: a `guard`, where it holds something, only that of a statement that is
  /// no value (`isTheValueOfABranch`), and a `fatalError` that of any statement.
  let isAStatement: Bool
  /// Whether it is the value of a branch of an `if` or a `switch` that gives one, where a `guard` does not compile.
  let isTheValueOfABranch: Bool
  private let call: FunctionCallExprSyntax
  /// `Swift.` where it is written.
  private let module: String
  /// Whether `Swift.` says that it is Swift's own, whatever else has the name there.
  var namesItsModule: Bool { !module.isEmpty }
  /// What a `precondition` or an `assert` holds.
  private let condition: LabeledExprSyntax?
  /// The message where one is given, and `file:` and `line:`.
  private let rest: ArraySlice<LabeledExprSyntax>

  init?(_ call: FunctionCallExprSyntax, among functions: Set<String> = Self.functions) {
    let name: String
    if let member = call.calledExpression.as(MemberAccessExprSyntax.self) {
      guard member.base?.trimmedDescription == "Swift" else { return nil }
      (name, module) = (member.declName.baseName.text, "Swift.")
    } else {
      name = call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text ?? ""
      module = ""
    }
    guard functions.contains(name), call.leftParen != nil, call.trailingClosure == nil,
      Self.isGivenAsSwifts(call.arguments, of: name)
    else { return nil }
    self.call = call
    function = name
    let given = Array(call.arguments)
    condition = Self.holdACondition.contains(name) ? given.first : nil
    rest = given.dropFirst(condition == nil ? 0 : 1)
    let statement = call.parent?.as(CodeBlockItemSyntax.self)
    isTheValueOfABranch = statement.map(Self.isTheValueOfABranch) ?? false
    isAStatement =
      statement != nil && (!isTheValueOfABranch || condition == nil || Self.isFalse(condition))
  }

  private static let holdACondition: Set = ["precondition", "assert"]

  /// Whether the arguments are those Swift's own function of the name takes: a condition with no label where it holds one,
  /// a message with none, then `file:` and `line:`, each but the condition left out or given, in that order.
  private static func isGivenAsSwifts(_ given: LabeledExprListSyntax, of function: String) -> Bool {
    var labels = given.map { $0.label?.text }[...]
    if holdACondition.contains(function) {
      guard let first = labels.popFirst(), first == nil else { return false }
    }
    for taken in [nil, "file", "line"] where !labels.isEmpty && labels.first == .some(taken) {
      labels.removeFirst()
    }
    return labels.isEmpty
  }

  /// Whether the statement is all of a branch of an `if` or a `switch` that gives a value: one that is given to something
  /// (`let a = if …`), or that is itself all of such a branch.
  private static func isTheValueOfABranch(_ statement: CodeBlockItemSyntax) -> Bool {
    guard let block = statement.parent?.as(CodeBlockItemListSyntax.self), block.count == 1,
      let holder = block.parent
    else { return false }
    // the clause's list and its #if
    if holder.is(IfConfigClauseSyntax.self) {
      return holder.parent?.parent?.parent?.as(CodeBlockItemSyntax.self).map(isTheValueOfABranch)
        ?? false
    }
    var whole: Syntax
    if let ofAnIf = holder.parent?.as(IfExprSyntax.self) {
      whole = Syntax(ofAnIf)
      // an else if stands in the if before it
      while let before = whole.parent?.as(IfExprSyntax.self) { whole = Syntax(before) }
    } else if holder.is(SwitchCaseSyntax.self) {
      var above = holder.parent
      while let here = above, !here.is(SwitchExprSyntax.self) { above = here.parent }
      guard let found = above else { return false }
      whole = found
    } else {
      return false
    }
    guard let itself = whole.parent?.as(ExpressionStmtSyntax.self) else { return true }
    return itself.parent?.as(CodeBlockItemSyntax.self).map(isTheValueOfABranch) ?? false
  }

  private static func isFalse(_ condition: LabeledExprSyntax?) -> Bool {
    condition?.expression.as(BooleanLiteralExprSyntax.self)?.literal.tokenKind == .keyword(.false)
  }

  /// Whether it is a `precondition(false, …)` or an `assertionFailure` with statements after it, as one the compiler wants
  /// for a value to return: it warns of each that stands after a `fatalError`, which it knows never returns.
  var stopsWhatFollows: Bool {
    (holdsNothing || function == "assertionFailure") && Self.follower(of: call.parent) != nil
  }

  /// Whether its condition is `false`.
  private var holdsNothing: Bool { Self.isFalse(condition) }

  /// The condition whose failure it tells of, nil where it is reached only once something failed: it is then written as a
  /// `fatalError` alone, and else in a `guard`.
  var held: String? { holdsNothing ? nil : condition?.expression.trimmedDescription }

  /// Whether `one-gate format` writes it: the rest are the refusal's to tell.
  var isWrittenByTheFormat: Bool {
    function != "fatalError" && isAStatement && saysWhy && !stopsWhatFollows
  }

  /// Where a statement stands that runs only once the one before it has.
  private enum Follower {
    case inItsBlock
    /// After the `#if` that the one before stands in a clause of, whose other clauses it runs after too.
    case afterItsClause
  }

  /// The place of a statement after this one that runs only once this one has: in its block, and where the block is an
  /// `#if`'s or a `do`'s, after that; nil where there is none. What stands after a `do` with a `catch` runs once that
  /// took an error too.
  private static func follower(of statement: Syntax?) -> Follower? {
    guard let statement = statement?.as(CodeBlockItemSyntax.self),
      let block = statement.parent?.as(CodeBlockItemListSyntax.self)
    else { return nil }
    if block.last?.id != statement.id { return .inItsBlock }
    if let clause = block.parent?.as(IfConfigClauseSyntax.self) {
      return follower(of: clause.parent?.parent?.parent).map { _ in .afterItsClause }
    }
    guard let done = block.parent?.parent?.as(DoStmtSyntax.self), done.catchClauses.isEmpty else {
      return nil
    }
    return follower(of: done.parent)
  }

  /// What is said to do with the statements after it, once it is written as what never returns: "" where none stands there.
  var mendOfWhatFollows: String {
    guard stopsWhatFollows, let follower = Self.follower(of: call.parent) else { return "" }
    return switch follower {
    case .inItsBlock:
      ", and delete the statements after it, which never run and which the compiler then warns of"
    case .afterItsClause:
      ", and move the statements after its #if into the clauses that hold no stop, an #else where there is none, as they "
        + "never run where this one is built and the compiler then warns of them"
    }
  }

  static let functions: Set = ["fatalError", "precondition", "preconditionFailure"]

  /// The message, where one is given that is not the empty one.
  var message: ExprSyntax? {
    guard let given = rest.first, given.label == nil,
      given.expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue != ""
    else { return nil }
    return given.expression
  }

  var saysWhy: Bool { message != nil }

  /// The call as the rule wants it, its message as it was written and each comment in it kept. `…` stands for a message
  /// that is not given. `name` is the function it then calls: `fatalError`, or a mark in its place (`StopsWritten`).
  func written(calling name: String) -> String {
    written(saying: saysWhy ? rest : rest.drop { $0.label == nil }) { "\(module)\(name)(\($0))" }
  }

  /// What is said of it where it is no statement whose place that takes, "" where it is one.
  var toBeAStatement: String {
    if isAStatement { return "" }
    return isTheValueOfABranch
      ? "a statement of its own, so the if or switch whose value it is here is written as one that gives none first"
      : "a statement of its own, so the expression that holds this one is written as an if first"
  }

  /// The throw that says the same, written as above: an error is given the message alone, as `file:` and `line:` are a
  /// stop's to print. `error` is the type, whose `init(description:)` takes it.
  func thrown(as error: String) -> String {
    written(saying: saysWhy ? rest.prefix(1) : []) { "throw \(error)(description: \($0))" }
  }

  private func written(
    saying given: ArraySlice<LabeledExprSyntax>, by ending: (String) -> String
  ) -> String {
    var why = Written()
    // the compiler warns of what stands after a guard of false, so the comments of one stand before the message
    if held == nil {
      why.add(commentsOf: call.leftParen?.trailingTrivia)
      if let condition { why.add(commentsAround: condition) }
    }
    if !saysWhy { why.add(given.isEmpty ? "\"…\"" : "\"…\", ") }
    if let first = given.first, let last = given.last {
      why.add(commentsOf: first.leadingTrivia)
      why.add(
        text(
          from: first.positionAfterSkippingLeadingTrivia,
          to: last.expression.endPositionBeforeTrailingTrivia)
      )
      why.add(commentsOf: last.expression.trailingTrivia)
      why.add(commentsOf: last.trailingComma?.trailingTrivia)
    }
    why.add(commentsOf: call.rightParen?.leadingTrivia)
    let stop = ending(why.closed)
    guard let condition, held != nil else { return stop }

    var holds = Written()
    holds.add(commentsOf: call.leftParen?.trailingTrivia)
    holds.add(commentsOf: condition.leadingTrivia)
    holds.add(conditionOfAGuard(condition.expression))
    holds.add(commentsAfter: condition)
    return "guard \(holds.closed) else { \(stop) }"
  }

  private func text(from start: AbsolutePosition, to end: AbsolutePosition) -> String {
    let first = call.position.utf8Offset
    let bytes = call.syntaxTextBytes[(start.utf8Offset - first)..<(end.utf8Offset - first)]
    return String(decoding: bytes, as: UTF8.self)
  }

  /// The condition with each call that ends in a closure put in parentheses, as `guard a.contains { … } else` reads the
  /// closure's brace as a block's. The parentheses are around that call and not around the whole, as swift-format takes
  /// those away.
  private func conditionOfAGuard(_ condition: ExprSyntax) -> String {
    let calls = CallsEndingInAClosure(viewMode: .sourceAccurate)
    calls.walk(condition)
    var written = ""
    var at = condition.positionAfterSkippingLeadingTrivia
    for call in calls.found {
      let (start, end) = (
        call.positionAfterSkippingLeadingTrivia, call.endPositionBeforeTrailingTrivia
      )
      written += "\(text(from: at, to: start))(\(text(from: start, to: end)))"
      at = end
    }
    return written + text(from: at, to: condition.endPositionBeforeTrailingTrivia)
  }
}

/// The outermost calls of an expression whose braces stand in no parentheses, brackets or braces of it, in its order.
private final class CallsEndingInAClosure: SyntaxVisitor {
  private(set) var found: [Syntax] = []

  private func visit(_ node: some SyntaxProtocol, hasBraces: Bool) -> SyntaxVisitorContinueKind {
    guard hasBraces else { return .visitChildren }
    found.append(Syntax(node))
    return .skipChildren
  }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    visit(
      node,
      hasBraces: node.trailingClosure != nil || node.calledExpression.is(ClosureExprSyntax.self))
  }
  override func visit(_ node: SubscriptCallExprSyntax) -> SyntaxVisitorContinueKind {
    visit(node, hasBraces: node.trailingClosure != nil)
  }
  override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
    visit(node, hasBraces: node.trailingClosure != nil)
  }
  override func visit(_: LabeledExprListSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: ArrayExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: DictionaryExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}

/// A text put together of code and the comments beside it, which swift-format lays out afterwards: a comment that stood
/// on a line of its own begins one, and what follows a comment to the line's end is on the next.
private struct Written {
  private var text = ""
  private var isInALineComment = false

  var closed: String { isInALineComment ? "\(text)\n" : text }

  mutating func add(_ code: String) {
    text = closed + code
    isInALineComment = false
  }

  mutating func add(commentsAround given: LabeledExprSyntax) {
    add(commentsOf: given.leadingTrivia)
    add(commentsAfter: given)
  }

  mutating func add(commentsAfter given: LabeledExprSyntax) {
    add(commentsOf: given.expression.trailingTrivia)
    add(commentsOf: given.trailingComma?.leadingTrivia)
    add(commentsOf: given.trailingComma?.trailingTrivia)
  }

  mutating func add(commentsOf trivia: Trivia?) {
    var isOnALineOfItsOwn = false
    for piece in trivia ?? [] {
      switch piece {
      case .newlines, .carriageReturns, .carriageReturnLineFeeds: isOnALineOfItsOwn = true
      case .lineComment(let comment), .docLineComment(let comment):
        add("\(isOnALineOfItsOwn && !isInALineComment ? "\n" : " ")\(comment)")
        isInALineComment = true
      case .blockComment(let comment), .docBlockComment(let comment):
        add("\(isOnALineOfItsOwn && !isInALineComment ? "\n" : " ")\(comment) ")
      default: break
      }
    }
  }
}

/// A text whose stops the format wrote, each with a mark for its `fatalError`.
///
/// swift-format is given the text with its marks, so that each stop is found again in what it lays out: its UseEarlyExits
/// puts an `else` that returns before the block it followed, with the stops of both, so to count them would name
/// another's line. A mark is as wide as `fatalError`, so the lines break where they would with that.
struct StopsWritten {
  /// The mark of each stop written and its message's source, which has the marks of the stops in it.
  fileprivate(set) var stops: [(mark: String, message: String)] = []

  /// `text`, which has the marks, as it is to stand in the file.
  func withoutMarks(_ text: String) -> String {
    stops.reduce(text) { $0.replacing($1.mark, with: "fatalError") }
  }

  /// Each stop written as it stands in `laidOut`, the marked text as swift-format left it, in its order: the line of its
  /// `fatalError`, and its message as its writer broke it into lines. `file` is the file's name to its reader.
  func places(in laidOut: String, of file: String) throws -> [(line: Int, message: String)] {
    try stops.map { mark, message in
      guard let place = laidOut.firstRange(of: mark) else {
        throw Refused(
          "\(file) is left as it was, as is every other Swift file: swift-format's layout lacks the stop "
            + "whose message is \(withoutMarks(message)): write that precondition or preconditionFailure as a fatalError by "
            + "hand, and run one-gate format again")
      }
      return (place.lowerBound, withoutMarks(message))
    }
    .sorted { $0.0 < $1.0 }
    .map { place, message in (line(of: place, in: laidOut), message) }
  }
}

/// What the format writes of the stops in `text`: each that the rule refuses and the format can write
/// (`isWrittenByTheFormat`), as the rule wants it. It is nil where there is none: a test's are left, as there no stop is
/// to be, and so are those of a file that does not parse. `marked` is the text with a mark at each stop written.
func withStopsThatSayWhy(_ text: String) -> (marked: String, stops: StopsWritten)? {
  var marked = text
  var written = StopsWritten()
  var number = 9_999
  func nextMark() -> String {
    // a name the text has already is no mark, as it would be written back as fatalError
    repeat { number += 1 } while text.contains("fatal\(number)")
    return "fatal\(number)"
  }
  while true {
    let tree = Parser.parse(source: marked)
    if tree.hasError || importsATestFramework(tree) { break }
    let stops = StopsToWrite(viewMode: .sourceAccurate)
    stops.walk(tree)
    if stops.found.isEmpty { break }
    var bytes = tree.syntaxTextBytes
    for (call, stop, message) in stops.found.reversed() {
      let mark = nextMark()
      written.stops.append((mark, message))
      let start = call.positionAfterSkippingLeadingTrivia.utf8Offset
      bytes.replaceSubrange(
        start..<call.endPositionBeforeTrailingTrivia.utf8Offset,
        with: stop.written(calling: mark).utf8)
    }
    // one that holds another in a closure is written on the next pass
    marked = String(decoding: bytes, as: UTF8.self)
  }
  return written.stops.isEmpty ? nil : (marked, written)
}

/// The stops to write that hold no other: the message of one that does is kept with that one as it is then written.
private final class StopsToWrite: SyntaxVisitor {
  private(set) var found: [(call: FunctionCallExprSyntax, stop: Stop, message: String)] = []

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    guard let stop = Stop(node), stop.isWrittenByTheFormat, let message = stop.message else {
      return .visitChildren
    }
    if let last = found.last, node.position < last.call.endPosition { found.removeLast() }
    found.append((node, stop, message.trimmedDescription))
    return .visitChildren
  }
}
