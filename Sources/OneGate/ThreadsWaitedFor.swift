import SwiftSyntax

/// The threads that a function starts itself and waits for: each closure of a `Thread` that a `DispatchGroup` of the
/// function's own holds, so that it has ended before the function goes on past the group's `wait()`. What the syntax
/// does not tell for certain is none of them.
struct ThreadsWaitedFor {
  /// The closures, each by its id.
  let closures: Set<SyntaxIdentifier>

  init(startedIn function: Syntax) {
    guard let body = Self.body(of: function) else {
      closures = []
      return
    }
    closures = body.compactMap { groupMade(by: $0) }.reduce(into: []) { held, group in
      held.formUnion(Self.closures(heldBy: group, in: function, body))
    }
  }

  private static func body(of function: Syntax) -> CodeBlockItemListSyntax? {
    if let getter = function.as(AccessorBlockSyntax.self) {
      // a getter with no `get`
      return getter.accessors.as(CodeBlockItemListSyntax.self)
    }
    return function.as(FunctionDeclSyntax.self)?.body?.statements
      ?? function.as(InitializerDeclSyntax.self)?.body?.statements
      ?? function.as(AccessorDeclSyntax.self)?.body?.statements
  }

  /// Those that `group`, the name of a group that `body` makes, holds. None where the group is named otherwise than by
  /// `enter()`, `leave()` and `wait()` where each belongs, as who else holds it may leave it before a thread has ended.
  private static func closures(
    heldBy group: String, in function: Syntax, _ body: CodeBlockItemListSyntax
  ) -> Set<SyntaxIdentifier> {
    let started = ThreadsStarted(in: function)
    let held = started.closures.filter { closure in
      leaves(closure, group) && isEntered(group, before: closure, in: function)
        && isWaitedFor(group, after: closure, in: body)
    }
    let named = function.tokens(viewMode: .sourceAccurate).count { $0.identifier?.name == group }
    let entered = started.statements.count { isACall(of: "enter", on: group, $0) }
    let waited = body.count { isACall(of: "wait", on: group, $0) }
    // its declaration, each `enter()`, each `wait()`, and the one `leave()` of each thread
    return named == 1 + entered + waited + held.count ? Set(held.map(\.id)) : []
  }

  /// Whether the thread leaves the group as the last thing it does: by the closure's last statement, with no `defer`
  /// that would run after it, or by a `defer` that is the closure's first and so the last to run.
  private static func leaves(_ closure: ClosureExprSyntax, _ group: String) -> Bool {
    let last = closure.statements.last.map { isACall(of: "leave", on: group, $0) } == true
    let deferred = closure.statements.compactMap { $0.item.as(DeferStmtSyntax.self) }
    if last { return deferred.isEmpty }
    guard let first = closure.statements.first?.item.as(DeferStmtSyntax.self) else { return false }
    let done = first.body.statements
    return done.count == 1 && done.allSatisfy { isACall(of: "leave", on: group, $0) }
  }

  /// Whether an `enter()` stands before the statement that makes the thread, in the same block and for no other thread
  /// that leaves the group: one that does not needs none.
  private static func isEntered(
    _ group: String, before closure: ClosureExprSyntax, in function: Syntax
  ) -> Bool {
    guard let making = statement(around: closure, below: function),
      let block = making.parent?.as(CodeBlockItemListSyntax.self)
    else { return false }
    func threadsMade(by statement: CodeBlockItemSyntax) -> Int {
      ThreadsStarted(in: Syntax(statement)).closures.count {
        leaves($0, group) && Self.statement(around: $0, below: function)?.id == statement.id
      }
    }
    var entered = 0
    for statement in block {
      if statement.id == making.id { break }
      entered +=
        isACall(of: "enter", on: group, statement) ? 1 : -threadsMade(by: statement)
    }
    return entered >= threadsMade(by: making)
  }

  /// Whether the function comes to a `wait()` with no limit once it made the thread, whatever happens between: one that
  /// is a statement of the function's body itself, with nothing before it that may leave the function.
  private static func isWaitedFor(
    _ group: String, after closure: ClosureExprSyntax, in body: CodeBlockItemListSyntax
  ) -> Bool {
    let from = body.drop { !($0.position..<$0.endPosition).contains(closure.position) }
    guard let wait = from.firstIndex(where: { isACall(of: "wait", on: group, $0) }) else {
      return false
    }
    return from[..<wait].allSatisfy { !mayLeaveTheFunction(Syntax($0)) }
  }

  /// The innermost statement that holds the closure, nil where that is one of another closure or function within this
  /// one, or where a `defer` holds it, which may run after the `wait()` that stands below it, or the condition of a loop,
  /// which makes a thread each time it is asked.
  private static func statement(
    around closure: ClosureExprSyntax, below function: Syntax
  ) -> CodeBlockItemSyntax? {
    var innermost: CodeBlockItemSyntax?
    var part = Syntax(closure)
    var above = closure.parent
    while let here = above, here.id != function.id {
      if here.is(ClosureExprSyntax.self) || here.is(FunctionDeclSyntax.self)
        || here.is(AccessorBlockSyntax.self) || here.is(DeferStmtSyntax.self)
      {
        return nil
      }
      if innermost == nil, isAskedEachTime(part, by: here) { return nil }
      innermost = innermost ?? here.as(CodeBlockItemSyntax.self)
      (part, above) = (here, here.parent)
    }
    return innermost
  }

  /// Whether `part`, which is no body, is run each time the loop goes round: what a `for` goes over is made once.
  private static func isAskedEachTime(_ part: Syntax, by loop: Syntax) -> Bool {
    loop.is(WhileStmtSyntax.self) || loop.is(RepeatStmtSyntax.self)
      || loop.is(ForStmtSyntax.self) && part.is(WhereClauseSyntax.self)
  }
}

/// `running` of `let running = DispatchGroup()`.
private func groupMade(by statement: CodeBlockItemSyntax) -> String? {
  guard let variable = statement.item.as(VariableDeclSyntax.self),
    variable.bindingSpecifier.text == "let", variable.bindings.count == 1,
    let binding = variable.bindings.first,
    let call = binding.initializer?.value.as(FunctionCallExprSyntax.self),
    ["DispatchGroup", "Dispatch.DispatchGroup"].contains(chainOnOneLine(call.calledExpression))
  else { return nil }
  return binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.identifier?.name
}

/// Whether the statement is `group.method()` and nothing more: `wait(timeout: …)` is none.
private func isACall(of method: String, on group: String, _ statement: CodeBlockItemSyntax) -> Bool
{
  guard let call = statement.item.as(FunctionCallExprSyntax.self), call.arguments.isEmpty,
    call.trailingClosure == nil,
    let member = call.calledExpression.as(MemberAccessExprSyntax.self),
    member.declName.baseName.text == method
  else { return false }
  return member.base?.as(DeclReferenceExprSyntax.self)?.baseName.identifier?.name == group
}

/// Whether a `return`, a `throw` or a `try` stands there that is no closure's or function's within it: past it nothing
/// would wait for the threads. A `try` in a `do` that catches is taken for one that leaves, as a `catch` may take some
/// errors alone.
private func mayLeaveTheFunction(_ node: Syntax) -> Bool {
  let reader = WaysOut(viewMode: .sourceAccurate)
  reader.walk(node)
  return reader.isThereOne
}

private final class WaysOut: SyntaxVisitor {
  private(set) var isThereOne = false

  override func visit(_: ReturnStmtSyntax) -> SyntaxVisitorContinueKind {
    isThereOne = true
    return .skipChildren
  }

  override func visit(_: ThrowStmtSyntax) -> SyntaxVisitorContinueKind {
    isThereOne = true
    return .skipChildren
  }

  override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
    if node.questionOrExclamationMark == nil, !isTakenByAMarkedTry(node) { isThereOne = true }
    return .visitChildren
  }

  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: AccessorBlockSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}

/// What a function does itself, and no closure or function within it: its statements, and the closures it gives a
/// `Thread`, by `Thread { … }`, `Thread(block: { … })` or `Thread.detachNewThread { … }`.
private final class ThreadsStarted: SyntaxVisitor {
  private(set) var closures: [ClosureExprSyntax] = []
  private(set) var statements: [CodeBlockItemSyntax] = []
  private let function: SyntaxIdentifier

  init(in function: Syntax) {
    self.function = function.id
    super.init(viewMode: .sourceAccurate)
    walk(function)
  }

  override func visit(_ node: CodeBlockItemSyntax) -> SyntaxVisitorContinueKind {
    statements.append(node)
    return .visitChildren
  }

  override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
    let started = [
      "Thread", "Thread.init", "Thread.detachNewThread", "Foundation.Thread",
      "Foundation.Thread.init", "Foundation.Thread.detachNewThread",
    ]
    if let called = callGiven(node)?.calledExpression, started.contains(chainOnOneLine(called)) {
      closures.append(node)
    }
    return .skipChildren
  }

  override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
    node.id == function ? .visitChildren : .skipChildren
  }

  override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {
    node.id == function ? .visitChildren : .skipChildren
  }
}

/// The call that a closure is given to, behind it or among its arguments.
func callGiven(_ closure: ClosureExprSyntax) -> FunctionCallExprSyntax? {
  closure.parent?.as(FunctionCallExprSyntax.self)
    ?? closure.parent?.as(LabeledExprSyntax.self)?.parent?.parent?.as(FunctionCallExprSyntax.self)
}
