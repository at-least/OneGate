import SwiftParser
import SwiftSyntax

/// A call that stops the program: `fatalError`, `precondition` or `preconditionFailure`, with `Swift.` before it or not.
///
/// The rule `stop-says-why` wants each to be a `fatalError` with its reason, as a release build prints the message of no
/// other: with Swift 6.4.3 on Linux, a program built by `swiftc -O stop.swift -o stop` printed `Fatal error: said` for
/// `fatalError("said")`, and for `precondition(a == b, "said")` and `preconditionFailure("said")` ended by the same signal
/// and printed nothing. Built by `swiftc -Onone` it printed all three. `assert` and `assertionFailure` stop no release build.
struct Stop {
  /// The function, without `Swift.`.
  let function: String
  /// Whether the call is a statement of its own, whose place a `guard` can take.
  let isAStatement: Bool
  private let call: FunctionCallExprSyntax
  /// `Swift.` where it is written.
  private let module: String
  /// What a `precondition` holds.
  private let condition: LabeledExprSyntax?
  /// The message where one is given, and `file:` and `line:`.
  private let rest: ArraySlice<LabeledExprSyntax>

  init?(_ call: FunctionCallExprSyntax) {
    let name: String
    if let member = call.calledExpression.as(MemberAccessExprSyntax.self) {
      guard member.base?.trimmedDescription == "Swift" else { return nil }
      (name, module) = (member.declName.baseName.text, "Swift.")
    } else {
      name = call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text ?? ""
      module = ""
    }
    guard Self.functions.contains(name), call.leftParen != nil, call.trailingClosure == nil else {
      return nil
    }
    self.call = call
    function = name
    isAStatement = call.parent?.is(CodeBlockItemSyntax.self) == true
    let given = Array(call.arguments)
    condition = name == "precondition" ? given.first : nil
    rest = given.dropFirst(condition == nil ? 0 : 1)
  }

  /// Whether it is a `precondition(false, …)` with statements after it, as one the compiler wants for a value to return:
  /// it warns of each that stands after a `fatalError`, which it knows never returns.
  var stopsWhatFollows: Bool {
    condition?.expression.as(BooleanLiteralExprSyntax.self)?.literal.tokenKind == .keyword(.false)
      && Self.isFollowed(call.parent)
  }

  /// Whether `onegate format` writes it: the rest are the refusal's to tell.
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

  /// Whether a message is given that is not the empty one.
  var saysWhy: Bool {
    guard let message = rest.first, message.label == nil else { return false }
    return message.expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue != ""
  }

  /// The call as the rule wants it, its message as it was written and each comment in it kept. `…` stands for a message
  /// that is not given. `function` is what it calls, `fatalError` but in a copy the places are read from (`StopsWritten`).
  func written(calling function: String) -> String {
    var why = Written()
    if condition == nil { why.add(commentsOf: call.leftParen?.trailingTrivia) }
    let given = saysWhy ? rest : rest.drop { $0.label == nil }
    if !saysWhy { why.add(given.isEmpty ? "\"…\"" : "\"…\", ") }
    if let first = given.first, let last = given.last {
      why.add(commentsOf: first.leadingTrivia)
      why.add(
        text(
          from: first.positionAfterSkippingLeadingTrivia, to: last.endPositionBeforeTrailingTrivia)
      )
      why.add(commentsOf: last.trailingTrivia)
    }
    why.add(commentsOf: call.rightParen?.leadingTrivia)
    let stop = "\(module)\(function)(\(why.closed))"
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

/// A text whose stops the format wrote.
///
/// Where each `fatalError` stands once swift-format has laid the text out is read from a copy of it, `marked`, laid out
/// too, in which each has a mark for its name. To count them would not do: swift-format's UseEarlyExits puts an `else`
/// that returns before the block it followed, with the stops of both. A mark is as wide as `fatalError`, so the lines
/// break in the copy where they break in the file.
struct StopsWritten {
  fileprivate(set) var marked: String
  /// The mark of each stop written, in no order.
  fileprivate(set) var marks: [String] = []

  /// The text as the file has it.
  var text: String { withoutMarks(marked) }

  fileprivate func withoutMarks(_ text: String) -> String {
    marks.reduce(text) { $0.replacing($1, with: "fatalError") }
  }

  /// Each stop written as it stands in `left`, the file as the layout left it, in its order: the line of its
  /// `fatalError`, and its message as the source has it. It is read from `copy`, `marked` as the layout left that, or from
  /// `marked` itself where the layout left the file as it was (a file it refuses, or a `.swift-format-ignore` names). The
  /// line is nil where the file is neither, as after a layout that a signal ended.
  func places(in left: String, copy: String) -> [(line: Int?, message: String)] {
    let same = [copy, marked].first { withoutMarks($0) == left }
    let tree = Parser.parse(source: same ?? marked)
    let calls = CallsOfMarks(marks: Set(marks))
    calls.walk(tree)
    let lines = SourceLocationConverter(fileName: "", tree: tree)
    return calls.found.map { called, message in
      (
        same.map { _ in lines.location(for: called.positionAfterSkippingLeadingTrivia).line },
        withoutMarks(message.trimmedDescription)
      )
    }
  }
}

private final class CallsOfMarks: SyntaxVisitor {
  private let marks: Set<String>
  private(set) var found: [(called: TokenSyntax, message: ExprSyntax)] = []

  init(marks: Set<String>) {
    self.marks = marks
    super.init(viewMode: .sourceAccurate)
  }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    let called =
      node.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName
      ?? node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName
    if let called, marks.contains(called.text), let message = node.arguments.first {
      found.append((called, message.expression))
    }
    return .visitChildren
  }
}

/// `text` with each stop the rule refuses that the format writes (`isWrittenByTheFormat`) as the rule wants it. A test's
/// are left, as there no stop is to be, and so is a file that does not parse.
func withStopsThatSayWhy(_ text: String) -> StopsWritten {
  var written = StopsWritten(marked: text)
  var number = 9_999
  func nextMark() -> String {
    // a name the text has already is no mark, as it would be written back as fatalError
    repeat { number += 1 } while text.contains("fatal\(number)")
    return "fatal\(number)"
  }
  while true {
    let tree = Parser.parse(source: written.marked)
    if tree.hasError || importsATestFramework(tree) { return written }
    let stops = StopsToWrite(viewMode: .sourceAccurate)
    stops.walk(tree)
    if stops.found.isEmpty { return written }
    var bytes = tree.syntaxTextBytes
    for (call, stop) in stops.found.reversed() {
      let mark = nextMark()
      written.marks.append(mark)
      let start = call.positionAfterSkippingLeadingTrivia.utf8Offset
      bytes.replaceSubrange(
        start..<call.endPositionBeforeTrailingTrivia.utf8Offset,
        with: stop.written(calling: mark).utf8)
    }
    // one in a closure of another's condition is written on the next pass
    written.marked = String(decoding: bytes, as: UTF8.self)
  }
}

private final class StopsToWrite: SyntaxVisitor {
  private(set) var found: [(call: FunctionCallExprSyntax, stop: Stop)] = []

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    guard let stop = Stop(node), stop.isWrittenByTheFormat else { return .visitChildren }
    found.append((node, stop))
    return .skipChildren
  }
}
