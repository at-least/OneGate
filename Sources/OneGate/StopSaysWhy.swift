import SwiftParser
import SwiftSyntax

/// A call that stops the program: `fatalError`, `precondition` or `preconditionFailure`, with `Swift.` before it or not.
///
/// The rule `stop-says-why` wants each to be a `fatalError` with its reason, as a release build prints the message of no
/// other: with Swift 6.4.3 on Linux, a program built by `swiftc -O stop.swift -o stop` printed `Fatal error: said` for
/// `fatalError("said")`, and for `precondition(a == b, "said")` and `preconditionFailure("said")` ended by the same signal
/// and printed nothing. Built by `swiftc -Onone` it printed all three. `assert` and `assertionFailure` stop no release
/// build, and are the rule `no-assert`'s, which reads them as a `Stop` too, as its mend is the same.
struct Stop {
  /// The function, without `Swift.`.
  let function: String
  /// Whether the call is a statement of its own, whose place a `guard` can take.
  let isAStatement: Bool
  private let call: FunctionCallExprSyntax
  /// `Swift.` where it is written.
  private let module: String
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
    guard functions.contains(name), call.leftParen != nil, call.trailingClosure == nil else {
      return nil
    }
    self.call = call
    function = name
    isAStatement = call.parent?.is(CodeBlockItemSyntax.self) == true
    let given = Array(call.arguments)
    condition = ["precondition", "assert"].contains(name) ? given.first : nil
    rest = given.dropFirst(condition == nil ? 0 : 1)
  }

  /// Whether it is a `precondition(false, …)` or an `assertionFailure` with statements after it, as one the compiler wants
  /// for a value to return: it warns of each that stands after a `fatalError`, which it knows never returns.
  var stopsWhatFollows: Bool {
    (holdsNothing || function == "assertionFailure") && Self.isFollowed(call.parent)
  }

  /// Whether its condition is `false`.
  private var holdsNothing: Bool {
    condition?.expression.as(BooleanLiteralExprSyntax.self)?.literal.tokenKind == .keyword(.false)
  }

  /// The condition whose failure it tells of, nil where it is reached only once something failed.
  var held: String? { holdsNothing ? nil : condition?.expression.trimmedDescription }

  /// Whether `one-gate format` writes it: the rest are the refusal's to tell.
  var isWrittenByTheFormat: Bool {
    function != "fatalError" && isAStatement && saysWhy && !stopsWhatFollows
  }

  /// Whether a statement stands after this one that runs only once this one has: in its block, and where the block is an
  /// `#if`'s or a `do`'s, after that.
  private static func isFollowed(_ statement: Syntax?) -> Bool {
    guard let statement = statement?.as(CodeBlockItemSyntax.self),
      let block = statement.parent?.as(CodeBlockItemListSyntax.self)
    else { return false }
    if block.last?.id != statement.id { return true }
    if let clause = block.parent?.as(IfConfigClauseSyntax.self) {
      return isFollowed(clause.parent?.parent?.parent)
    }
    return isFollowed(block.parent?.parent?.as(DoStmtSyntax.self)?.parent)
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

  /// The throw that says the same, written as above: an error is given the message alone, as `file:` and `line:` are a
  /// stop's to print. `error` is the type, whose `init(description:)` takes it.
  func thrown(as error: String) -> String {
    written(saying: saysWhy ? rest.prefix(1) : []) { "throw \(error)(description: \($0))" }
  }

  private func written(
    saying given: ArraySlice<LabeledExprSyntax>, by ending: (String) -> String
  ) -> String {
    var why = Written()
    if condition == nil { why.add(commentsOf: call.leftParen?.trailingTrivia) }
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
    guard let condition else { return stop }

    var holds = Written()
    holds.add(commentsOf: call.leftParen?.trailingTrivia)
    holds.add(commentsOf: condition.leadingTrivia)
    holds.add(conditionOfAGuard(condition.expression))
    holds.add(commentsOf: condition.expression.trailingTrivia)
    holds.add(commentsOf: condition.trailingComma?.leadingTrivia)
    holds.add(commentsOf: condition.trailingComma?.trailingTrivia)
    // the compiler warns of what stands after a guard of false
    return holds.closed == "false" ? stop : "guard \(holds.closed) else { \(stop) }"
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
