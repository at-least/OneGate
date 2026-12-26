import Foundation
import SwiftSyntax

/// What several threads share by waiting for one another, or by an atomic: what it holds has no one owner.
private let locks: Set = [
  "Mutex", "Atomic", "AtomicLazyReference", "NSLock", "NSRecursiveLock", "NSCondition",
  "NSConditionLock", "OSAllocatedUnfairLock", "os_unfair_lock", "os_unfair_lock_s",
  "os_unfair_lock_t", "DispatchSemaphore", "pthread_mutex_t", "pthread_rwlock_t", "ManagedAtomic",
  "NIOLock", "NIOLockedValueBox",
]

/// Those of `locks` that hold a value, in which threads can leave their answers.
private let locksOfAValue: Set = [
  "Mutex", "Atomic", "AtomicLazyReference", "OSAllocatedUnfairLock", "ManagedAtomic",
  "NIOLockedValueBox",
]

/// Why a lock may stand where the comment above it says so: each names what no task or actor can own.
enum KindOfException: String, CaseIterable {
  case outsideTheProcess = "outside-the-process"
  case signalHandler = "signal-handler"
  case synchronousCaller = "synchronous-caller"

  var isFor: String {
    switch self {
    case .outsideTheProcess:
      "a resource outside the process that takes one user at a time, as a database's writer or a child's pipe, held by the "
        + "one type that owns it"
    case .signalHandler:
      "what a C signal handler reads or writes, which can await nothing and may stop the program between any two "
        + "instructions, in an Atomic alone"
    case .synchronousCaller:
      "a caller that is not yours and does not await, which the reason names: a callback that the system makes and waits "
        + "for, or a synchronous requirement of a protocol that is the system's or of a package not your own; a "
        + "synchronous function of your own is none, and is made async or yields to a stream"
    }
  }

  static let list = allCases.map { "\($0.rawValue), for \($0.isFor)" }.joined(separator: "; ")
}

private let markOfAnException = "\(SwiftRule.oneOwner.rawValue):"
private let formOfAnException = "// \(markOfAnException) <kind>: <why>"

private let waysToOneOwner =
  "(1) a value that a task returns (async let, a task group), in place of a box that several write to; (2) an "
  + "AsyncStream that one task reads, and so owns the state, made with bufferingPolicy: .bufferingOldest(100), as the default has no "
  + "bound: its continuation's yield waits for nobody, and answers .dropped with the caller's own message where the stream "
  + "is full and .terminated where it has ended, upon either of which the caller fails or says what was lost (.bufferingNewest throws away the oldest message, for "
  + "where the latest value alone counts), and yield is what a synchronous function calls too, not a "
  + "Task { await owner.add(x) } each time, as two of those may arrive in either order; (3) an actor, for state that lives longer and that several ask for: read and write it with no await "
  + "between, as at each await other calls come in and change it, which a lock did not let them, so await before the "
  + "reading or after the writing, and where work must happen once for all who ask, keep its Task in the state, written "
  + "there before the first await (way 3 of one-owner in the README of https://github.com/at-least/one-gate)"

/// What mends state that threads share, the simplest first: the fix of `one-owner`, and of `sharing-is-checked` wherever
/// the compiler's check of it was turned off.
let fixOfSharedState =
  "give the state one owner, by the first of these that fits, as it is the simplest: \(waysToOneOwner). What no task can "
  + "own stays in a lock, a private let with \(formOfAnException) on the line right above it, the kind one of: "
  + "\(KindOfException.list). A synchronous function's own let that makes a lock that holds a value (let answers = "
  + "Mutex(…)), in which threads that it starts and waits for leave their answers, needs no such line, where no closure but "
  + "theirs names it, and each use of it, there and in the function itself, calls one of its methods. Those threads are "
  + "those of its DispatchQueue.concurrentPerform, and each Thread { … } that a group of its own holds: let running = "
  + "DispatchGroup() in the function's body, running.enter() before each Thread in the same block, running.leave() as the "
  + "last thing each does, and after them running.wait(), with no limit, in no branch and with no return, throw or try "
  + "between them and it"

/// What mends a lock that is handed on, over which no exception may stand: said of a parameter alone.
private let wayToHandOnALock =
  "hand on the type that holds the lock in its private let, in place of the lock, with a method for what is done under "
  + "it, as for state that a render callback of the system's reads"

/// What is wrong, and what mends it.
private struct Fault {
  let what: String
  let fix: String
}

/// What the rule `one-owner` finds in a file: each lock, once, at its declaration, and each exception that does not hold.
/// `isATest` has the exceptions alone judged, as a test may hold a lock.
func locksWithNoOneOwner(
  in tree: SourceFileSyntax, isATest: Bool, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = PlacesOfLocks(converter: converter)
  reader.walk(tree)
  let exceptions = exceptions(in: tree, converter: converter)
  var places = reader.places
  var found: [FoundInSwift] = []
  for exception in exceptions {
    // it answers for one lock, so of two on its line the second is found
    let under = places.firstIndex { $0.line == exception.line + 1 }.map { places.remove(at: $0) }
    let faults = exception.faults(above: under)
    if faults.isEmpty { continue }
    let what = faults.map(\.what).joined(separator: "; ")
    found.append((exception.line, what, faults.map(\.fix).joined(separator: "; ")))
  }
  if !isATest {
    // a lock that an init makes has its finding, or its exception, at the declaration
    found += places.filter { place in
      !place.takesTheAnswersOfItsThreads
        && !place.givenTo.allSatisfy {
          $0.contains { to in reader.places.contains { $0.takes(to) } }
        }
    }.map { place in
      (
        place.line,
        "\(place.what) names \(place.locks.joined(separator: " and ")), by which threads share what then has no one owner",
        place.isAParameter
          ? "\(fixOfSharedState). Where the lock stays, \(wayToHandOnALock)" : fixOfSharedState
      )
    }
  }
  return found.sorted { $0.line < $1.line }
}

// MARK: The exceptions

private struct Exception {
  let line: Int
  /// From its slashes on.
  let text: String
  let isALineOfItsOwn: Bool
  /// Whether the line under it is a comment too, as where its reason runs on.
  let isAboveAComment: Bool

  /// All that is wrong with it over the lock `place`, nil where none is declared on the next line.
  func faults(above place: PlaceOfALock?) -> [Fault] {
    var faults: [Fault] = []
    let said = text.drop { $0 == "/" }.drop(while: \.isWhitespace).dropFirst(
      markOfAnException.count)
    let parts = said.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
      .map { $0.trimmingCharacters(in: .whitespaces) }
    let kind = parts.first.flatMap(KindOfException.init)
    let why = parts.dropFirst().first ?? ""
    if kind == nil {
      faults.append(
        Fault(
          what:
            "the exception's kind is \(parts.first.flatMap { $0.isEmpty ? nil : $0 } ?? "not given"), which is none there is",
          fix: "write \(formOfAnException), the kind one of: \(KindOfException.list)"
        ))
    } else if why.isEmpty {
      faults.append(
        Fault(
          what: "the exception gives no reason",
          fix: "write after the kind why no task can own the state: \(formOfAnException)"
        ))
    } else if text != "// \(markOfAnException) \(parts[0]): \(why)" {
      faults.append(
        Fault(
          what: "the exception is not written as one is",
          fix: "write // \(markOfAnException) \(parts[0]): \(why)"
        ))
    }
    if !isALineOfItsOwn {
      faults.append(
        Fault(
          what: "the exception stands behind code",
          fix: "give it a line of its own, right above the private let of the lock"
        ))
    }
    if isAboveAComment {
      return faults + [
        Fault(
          what:
            "the line under the exception is a comment too, and an exception is one line, however long",
          fix:
            "write the whole of the reason on the exception's own line, however long, and put that line right above the "
            + "lock's private let, below its doc comment and any other, or delete the exception where the lock is gone"
        )
      ]
    }
    guard let place else {
      return faults + [
        Fault(
          what: "the exception has no declaration of a lock on the line under it",
          fix:
            "put it on the line right above the lock's private let, below its doc comment and each attribute that has a line "
            + "of its own, or delete it where the lock is gone"
        )
      ]
    }
    if let fault = place.standsWhereNoExceptionMay { faults.append(fault) }
    if kind == .signalHandler, place.locks != ["Atomic"] {
      faults.append(
        Fault(
          what:
            "\(KindOfException.signalHandler.rawValue) stands above \(place.locks.joined(separator: " and ")), and a handler "
            + "that waits for a lock may wait for ever, as the code it stopped may hold it",
          fix:
            "keep what the handler reads or writes in an Atomic, and nothing else in that declaration"
        ))
    }
    return faults
  }
}

private func exceptions(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [Exception] {
  let comments = lineComments(in: tree, converter: converter)
  let linesOfAComment = Set(comments.filter(\.isALineOfItsOwn).map(\.line))
  return comments.filter {
    $0.text.drop { $0 == "/" }.drop(while: \.isWhitespace).hasPrefix(markOfAnException)
  }.map {
    Exception(
      line: $0.line, text: $0.text, isALineOfItsOwn: $0.isALineOfItsOwn,
      isAboveAComment: linesOfAComment.contains($0.line + 1))
  }
}

/// Each `//` and `///` of the file, from its slashes on.
private func lineComments(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [(line: Int, text: String, isALineOfItsOwn: Bool)] {
  tree.tokens(viewMode: .sourceAccurate).flatMap { token in
    var found: [(line: Int, text: String, isALineOfItsOwn: Bool)] = []
    func read(_ trivia: Trivia, from start: AbsolutePosition, isAtALinesStart: Bool) {
      var at = start
      var isAtALinesStart = isAtALinesStart
      for piece in trivia {
        switch piece {
        case .newlines, .carriageReturns, .carriageReturnLineFeeds: isAtALinesStart = true
        case .lineComment(let text), .docLineComment(let text):
          found.append((converter.location(for: at).line, text, isAtALinesStart))
        default: break
        }
        at += piece.sourceLength
      }
    }
    read(
      token.leadingTrivia, from: token.position,
      isAtALinesStart: token.previousToken(viewMode: .sourceAccurate) == nil)
    read(
      token.trailingTrivia, from: token.endPositionBeforeTrailingTrivia, isAtALinesStart: false)
    return found
  }
}

// MARK: The places

/// What a call says of where the lock it makes goes.
private enum GivenTo {
  /// `Box(state: Mutex(0))`: `state` of `Box`; the label is `_` where none is written, `called` nil where nothing names it.
  case argument(label: String, called: String?)
  /// `state = Mutex(0)`.
  case assigned(name: String, of: HolderOfAName)
  /// `lock.initialize(to: os_unfair_lock())`, `locks[0] = NSLock()`: what `name` holds already.
  case held(name: String, of: HolderOfAName)
}

/// Whose a name is, where it is a member's.
private enum HolderOfAName {
  /// `state` and `self.state`: the type around them, nil outside every type, where the name is no member's.
  case typeAround(String?)
  /// `box.state`, of which the syntax does not tell the type.
  case anotherValue
}

/// One declaration, parameter or call that names a lock.
private struct PlaceOfALock {
  enum Kind {
    case variable(VariableDeclSyntax, PatternBindingSyntax)
    /// `function` is the name it is called by, its type's for an init's, nil where nothing names it.
    case parameter(label: String, name: String, function: String?)
    case declaration(name: String)
    case call
  }

  let id: SyntaxIdentifier
  let kind: Kind
  let line: Int
  /// Each once, in their order.
  var locks: [String]
  /// Of each time a lock is named here, what the lock made there may be given to, none where nothing says it.
  var givenTo: [[GivenTo]]

  var what: String {
    switch kind {
    case .variable(_, let binding): "the declaration of \(binding.pattern.trimmedDescription)"
    case .parameter(_, let name, _): "the parameter \(name)"
    case .declaration(let name): "the declaration of \(name)"
    case .call: "a call"
    }
  }

  var isAParameter: Bool {
    if case .parameter = kind { true } else { false }
  }

  /// Whether it may be what a call elsewhere in the file gives its lock to.
  func takes(_ given: GivenTo) -> Bool {
    switch (kind, given) {
    case (.variable(let variable, let binding), .argument(let label, let called)):
      // as an init that nobody wrote takes it
      let type =
        variable.parent?.is(MemberBlockItemSyntax.self) == true ? typeAround(variable) : nil
      return isGivenLater(variable, binding) && type != nil && label == name(of: binding)
        && (called == nil || called == type)
    case (.variable(let variable, let binding), .assigned(let name, let holder)):
      return isGivenLater(variable, binding) && isNamed(name, of: holder)
    case (.variable, .held(let name, let holder)): return isNamed(name, of: holder)
    case (.parameter(let label, _, let function), .argument(let given, let called)):
      return label == given && (called == nil || called == function)
    case (.parameter(_, let name, _), .assigned(let given, _)),
      (.parameter(_, let name, _), .held(let given, _)):
      return name == given
    case (.declaration, _), (.call, _): return false
    }
  }

  /// A let whose declaration makes its lock is given no other.
  private func isGivenLater(_ variable: VariableDeclSyntax, _ binding: PatternBindingSyntax) -> Bool
  {
    binding.initializer == nil || variable.bindingSpecifier.text == "var"
  }

  /// Whether the name `written` may be this variable's: a member of another type is named by its value.
  private func isNamed(_ written: String, of holder: HolderOfAName) -> Bool {
    guard case .variable(let variable, let binding) = kind, name(of: binding) == written else {
      return false
    }
    if variable.parent?.is(MemberBlockItemSyntax.self) != true { return true }
    return switch holder {
    case .typeAround(let type): type == typeAround(variable)
    case .anotherValue: true
    }
  }

  // MARK: Of an exception

  /// Only where one type, or one file, is the state's owner. `private` is that one: at the top of a file it is the
  /// file's, where swift-format has it in place of `fileprivate`; in a type `fileprivate` lets each other type of the
  /// file in, so that no one type owns the state.
  var standsWhereNoExceptionMay: Fault? {
    func fault(_ above: String) -> Fault {
      let handedOn = isAParameter ? ", and \(wayToHandOnALock)" : ""
      return Fault(
        what: "the exception stands above \(above)",
        fix:
          "hold the lock in a private let, stored in the one type that owns it or at the top of its file, and put the "
          + "exception above that\(handedOn); or do without the lock, by the first of these that fits: \(waysToOneOwner)"
      )
    }
    guard case .variable(let variable, _) = kind else {
      return fault("\(what), which owns no lock")
    }
    if variable.bindingSpecifier.text != "let" {
      return fault("a \(variable.bindingSpecifier.text), which may be another lock at its next use")
    }
    if takesTheAnswersOfItsThreads {
      return Fault(
        what:
          "the exception stands above a let that needs none, as threads that the function starts and waits for, by "
          + "DispatchQueue.concurrentPerform or by a DispatchGroup of its own, leave their answers in it",
        fix: "delete the exception"
      )
    }
    guard isStored(variable) else {
      return fault("a let inside a function, which no type and no file owns")
    }
    guard variable.modifiers.contains(where: { $0.name.text == "private" }) else {
      return fault("a let that is not private, so that others than its owner reach it")
    }
    return genericParameterItHolds.map { parameter in
      Fault(
        what:
          "the exception stands above a lock whose value is written with \(parameter), a generic parameter of the type "
          + "around it, so that one reason would cover every use of that type",
        fix:
          "hold the lock in the type that knows what the state is, in place of a box for any, and give the reason there; "
          + "or, where this type is the one owner of a real resource, name its state in a struct of its own (Mutex<State>) "
          + "and that resource in the reason; or, where the value is of another type, write that type (Mutex<Int>(…))"
      )
    }
  }

  /// In a type, or at the top of a file, inside an `#if` too.
  private func isStored(_ variable: VariableDeclSyntax) -> Bool {
    var above = variable.parent
    while let here = above {
      if here.is(MemberBlockSyntax.self) || here.is(SourceFileSyntax.self) { return true }
      let isInBetween =
        here.is(CodeBlockItemSyntax.self) || here.is(CodeBlockItemListSyntax.self)
        || here.is(MemberBlockItemSyntax.self) || here.is(MemberBlockItemListSyntax.self)
        || here.is(IfConfigClauseSyntax.self) || here.is(IfConfigClauseListSyntax.self)
        || here.is(IfConfigDeclSyntax.self)
      if !isInBetween { return false }
      above = here.parent
    }
    return false
  }

  /// The generic parameter of a type around the declaration that the type of its lock's value names, as `Mutex<Value>`
  /// and `Mutex<(value: Value?, count: Int)>` have it. A type named there that holds a `Value` itself is taken as it is,
  /// and a size (`Ring<let count: Int>`) makes no box for any value.
  private var genericParameterItHolds: String? {
    guard case .variable(let variable, let binding) = kind else { return nil }
    var parameters: Set<String> = []
    var above = variable.parent
    while let here = above {
      let clause = here.asProtocol((any WithGenericParametersSyntax).self)?.genericParameterClause
      for parameter in clause?.parameters ?? []
      where parameter.specifier?.tokenKind != .keyword(.let) {
        if let name = parameter.name.identifier?.name { parameters.insert(name) }
      }
      above = here.parent
    }
    let values = ValuesOfLocks(
      isWritten: binding.typeAnnotation?.tokens(viewMode: .sourceAccurate).contains {
        $0.tokenKind == .leftAngle
      } == true)
    values.walk(binding)
    return values.names.first(where: parameters.contains)
  }

  // MARK: The shape that needs no exception

  /// Whether it is a local `let` in which threads that the same function starts and waits for leave their answers,
  /// those of a `DispatchQueue.concurrentPerform` or those that a group of its own holds (`ThreadsWaitedFor`): a
  /// synchronous function has no task that could return them. The let makes the lock itself, as one that a call or a
  /// name gives it may be held elsewhere. Beside those threads' own closures no closure names the lock, but in a
  /// capture list that reads a value of it, and each use of it calls one of its methods, as nothing in the syntax tells
  /// whether another closure, or what the lock or a method of it is handed to, outlives the call.
  var takesTheAnswersOfItsThreads: Bool {
    guard case .variable(let variable, let binding) = kind, variable.bindingSpecifier.text == "let",
      let name = name(of: binding), locks.allSatisfy(locksOfAValue.contains), makesItsLock(binding),
      let function = functionAround(variable),
      function.isSynchronous
    else { return false }
    let uses = UsesOfALock(name: name, function: function.node)
    uses.walk(function.node)
    return uses.isInAThreadOfTheFunction && !uses.mayOutliveIt
  }

  /// `= Mutex(0)`, `= Mutex<Int>.init(0)` and `: Mutex<Int> = .init(0)`, and not `= registered(Mutex(0))`.
  private func makesItsLock(_ binding: PatternBindingSyntax) -> Bool {
    let value = (binding.initializer?.value).map(withNoTryOrUnsafe)
    guard let call = value?.as(FunctionCallExprSyntax.self) else { return false }
    guard let type = typeMade(by: call) else {
      return binding.typeAnnotation.flatMap { lock(namedBy: $0.type) } != nil
    }
    let name = type.as(GenericSpecializationExprSyntax.self)?.expression ?? type
    return lock(writtenAs: name) != nil
  }

  /// The function or the getter whose own body the declaration stands in, and none where that is a closure's.
  private func functionAround(
    _ variable: VariableDeclSyntax
  ) -> (node: Syntax, isSynchronous: Bool)? {
    var above = variable.parent
    while let here = above {
      if let function = here.as(FunctionDeclSyntax.self) {
        return (here, function.signature.effectSpecifiers?.asyncSpecifier == nil)
      }
      if let initializer = here.as(InitializerDeclSyntax.self) {
        return (here, initializer.signature.effectSpecifiers?.asyncSpecifier == nil)
      }
      if let accessor = here.as(AccessorDeclSyntax.self) {
        return (here, accessor.effectSpecifiers?.asyncSpecifier == nil)
      }
      // a getter with no `get`
      if here.is(AccessorBlockSyntax.self) { return (here, true) }
      if here.is(ClosureExprSyntax.self) || here.is(DeclSyntax.self) { return nil }
      above = here.parent
    }
    return nil
  }
}

/// Where a function names one of its lets: in the closure of a thread that it starts and waits for, and where it may
/// outlive the function.
private final class UsesOfALock: SyntaxVisitor {
  private(set) var isInAThreadOfTheFunction = false
  private(set) var mayOutliveIt = false
  private let name: String
  private let function: SyntaxIdentifier
  private let threads: ThreadsWaitedFor

  init(name: String, function: Syntax) {
    self.name = name
    self.function = function.id
    threads = ThreadsWaitedFor(startedIn: function)
    super.init(viewMode: .sourceAccurate)
  }

  /// `answers.withLock { answers in … }`: the closure's own `answers` is what the lock holds.
  override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
    // `[answers = answers.load()]`: the closure's own is what was read
    let isCapturedAnew =
      node.signature?.capture?.items.contains {
        $0.initializer != nil && $0.name.identifier?.name == name
      } == true
    let isNamedAnew =
      switch node.signature?.parameterClause {
      case .simpleInput(let names)?: names.contains { $0.name.identifier?.name == name }
      case .parameterClause(let clause)?:
        clause.parameters.contains { ($0.secondName ?? $0.firstName).identifier?.name == name }
      case nil: false
      }
    if !isCapturedAnew && !isNamedAnew { return .visitChildren }
    // what it captures is named outside it
    if let captured = node.signature?.capture { walk(captured) }
    return .skipChildren
  }

  /// `[answers]` keeps the lock as long as the closure lives; the `answers` of `[kept = answers]` is visited as any other.
  override func visit(_ node: ClosureCaptureSyntax) -> SyntaxVisitorContinueKind {
    let closure = node.parent?.parent?.parent?.parent?.as(ClosureExprSyntax.self)
    if node.initializer == nil, node.name.identifier?.name == name,
      closure.map(isOfAThreadWaitedFor) != true, !isDeclaredAnew(before: node)
    {
      mayOutliveIt = true
    }
    return .visitChildren
  }

  /// Whether a closure around `node` has a name of its own there in place of the lock's, by a statement before it:
  /// `{ let answers = 1; … }`. All that stands before that one still names the lock, as Swift 6.4.3 takes it, in the
  /// closure's own block as in a block or a closure within it, and so does its initializer (`let answers = answers.load()`).
  private func isDeclaredAnew(before node: some SyntaxProtocol) -> Bool {
    var above = node.parent
    while let here = above, here.id != function {
      if let closure = here.as(ClosureExprSyntax.self), let begins = whereItsOwnNameBegins(closure),
        node.position >= begins
      {
        return true
      }
      above = here.parent
    }
    return false
  }

  private func whereItsOwnNameBegins(_ closure: ClosureExprSyntax) -> AbsolutePosition? {
    let declared = closure.statements.lazy
      .flatMap { $0.item.as(VariableDeclSyntax.self).map { Array($0.bindings) } ?? [] }
      .first { OneGate.name(of: $0) == name }
    return declared.map { $0.initializer?.endPosition ?? $0.pattern.endPosition }
  }

  override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
    guard node.baseName.identifier?.name == name, !isAMember(node), !isDeclaredAnew(before: node)
    else { return .visitChildren }
    var closures: [ClosureExprSyntax] = []
    var below = Syntax(node)
    var above = node.parent
    while let here = above, here.id != function {
      // what a capture list names is read where the closure is made, and not in it
      if let closure = here.as(ClosureExprSyntax.self), !below.is(ClosureSignatureSyntax.self) {
        closures.append(closure)
      }
      // a function or a getter inside this one may be called at any time
      if here.is(FunctionDeclSyntax.self) || here.is(AccessorBlockSyntax.self) {
        mayOutliveIt = true
      }
      below = here
      above = here.parent
    }
    // handed on, or given another name, itself (`answers.self` too) or a method of it that is not called there
    let member = node.parent?.as(MemberAccessExprSyntax.self)
    let isCalled =
      member?.base?.id == node.id
      && member?.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.id == member?.id
    if !isCalled { mayOutliveIt = true }
    if closures.isEmpty { return .visitChildren }
    if closures.count == 1, isOfAThreadWaitedFor(closures[0]) {
      isInAThreadOfTheFunction = true
    } else {
      mayOutliveIt = true
    }
    return .visitChildren
  }

  private func isOfAThreadWaitedFor(_ closure: ClosureExprSyntax) -> Bool {
    let called = (callGiven(closure)?.calledExpression).map(chainOnOneLine)
    return threads.closures.contains(closure.id)
      || called == "DispatchQueue.concurrentPerform"
      || called == "Dispatch.DispatchQueue.concurrentPerform"
  }
}

private func name(of binding: PatternBindingSyntax) -> String? {
  binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.identifier?.name
}

private func isAMember(_ node: DeclReferenceExprSyntax) -> Bool {
  node.parent?.as(MemberAccessExprSyntax.self)?.declName.id == node.id
}

/// By the same name, or by two of the three that C's `os_unfair_lock` has: `os_unfair_lock_t` is the pointer to it.
private func isTheSameLock(_ one: String, _ other: String) -> Bool {
  one == other || [one, other].allSatisfy { $0.hasPrefix("os_unfair_lock") && locks.contains($0) }
}

/// The lock a type names, a module before it or not.
private func lock(namedBy type: some SyntaxProtocol) -> String? {
  let name: String?
  if let member = type.as(MemberTypeSyntax.self) {
    name = member.baseType.is(IdentifierTypeSyntax.self) ? member.name.identifier?.name : nil
  } else {
    name = type.as(IdentifierTypeSyntax.self)?.name.identifier?.name
  }
  return name.flatMap { locks.contains($0) ? $0 : nil }
}

/// The lock an expression names, a module before it or not.
private func lock(namedBy node: DeclReferenceExprSyntax) -> String? {
  guard let name = node.baseName.identifier?.name, locks.contains(name) else { return nil }
  if isAMember(node) {
    guard
      node.parent?.as(MemberAccessExprSyntax.self)?.base?.is(DeclReferenceExprSyntax.self) == true
    else { return nil }
  }
  return name
}

/// The lock that an expression is the name of, a module before it or not.
private func lock(writtenAs name: ExprSyntax) -> String? {
  let written =
    name.as(DeclReferenceExprSyntax.self) ?? name.as(MemberAccessExprSyntax.self)?.declName
  return written.flatMap { lock(namedBy: $0) }
}

/// What a call calls, the type where that is an init: `Mutex<Int>` of `Mutex<Int>(0)` and of `Mutex<Int>.init(0)`, nil
/// of `.init(0)`.
private func typeMade(by call: FunctionCallExprSyntax) -> ExprSyntax? {
  let member = call.calledExpression.as(MemberAccessExprSyntax.self)
  return member?.declName.baseName.text == "init" ? member?.base : call.calledExpression
}

private func withNoTryOrUnsafe(_ value: ExprSyntax) -> ExprSyntax {
  let inner =
    value.as(TryExprSyntax.self)?.expression ?? value.as(UnsafeExprSyntax.self)?.expression
  return inner.map(withNoTryOrUnsafe) ?? value
}

/// The names in the types of what a declaration's locks hold: those between a lock's angle brackets and, where none are
/// written, those of the type its argument says it is of.
private final class ValuesOfLocks: SyntaxVisitor {
  private(set) var names: [String] = []
  /// Whether the declaration's own type says what its lock holds: `: Mutex<Int> = Mutex(Value.bitWidth)`.
  private let isWritten: Bool

  init(isWritten: Bool) {
    self.isWritten = isWritten
    super.init(viewMode: .sourceAccurate)
  }

  private func add(_ clause: GenericArgumentClauseSyntax?) {
    if let clause { names += namesOfTypes(in: clause) }
  }

  /// `nil as Value?`, `Value()`, `[String: Value]()`, `Value?.none`, `Value?.some(first)`, and a tuple, an array or a dictionary with one of
  /// these in it. `MemoryLayout<Value>.size` is no `Value`, and what a function returns the syntax does not tell.
  private func addTheType(of written: ExprSyntax) {
    let value = withNoTryOrUnsafe(written)
    if let parts = value.as(SequenceExprSyntax.self)?.elements {
      let isACast = parts.dropLast().last?.is(UnresolvedAsExprSyntax.self) == true
      if isACast, let type = parts.last { names += namesOfTypes(in: type) }
    } else if let tuple = value.as(TupleExprSyntax.self) {
      for part in tuple.elements { addTheType(of: part.expression) }
    } else if let array = value.as(ArrayExprSyntax.self) {
      for element in array.elements { addTheType(of: element.expression) }
    } else if let elements = value.as(DictionaryExprSyntax.self)?.content.as(
      DictionaryElementListSyntax.self)
    {
      for element in elements {
        addTheType(of: element.key)
        addTheType(of: element.value)
      }
    } else if let type = value.as(FunctionCallExprSyntax.self).flatMap(typeMade) {
      if let called = type.as(MemberAccessExprSyntax.self) {
        // `Value?.some(first)`, and not `Value.make()`, which may be of any type
        if let base = called.base, isOfItsCases(base) { names += namesOfTypes(in: base) }
      } else {
        names += namesOfTypes(in: type)
      }
    } else if let base = value.as(MemberAccessExprSyntax.self)?.base,
      base.is(DeclReferenceExprSyntax.self) || isOfItsCases(base)
    {
      names += namesOfTypes(in: base)
    }
  }

  /// Whether it is written as an `Optional` or a `Result`, whose cases are of the type itself.
  private func isOfItsCases(_ type: ExprSyntax) -> Bool {
    // `Value?` is a type, and the `Value.shared?` of `Value.shared?.count` a value
    if let wrapped = type.as(OptionalChainingExprSyntax.self)?.expression {
      return isAType(wrapped)
    }
    let generic = (type.as(GenericSpecializationExprSyntax.self)?.expression).map(chainOnOneLine)
    return ["Optional", "Swift.Optional", "Result", "Swift.Result"].contains(generic)
  }

  private func isAType(_ written: ExprSyntax) -> Bool {
    if let wrapped = written.as(OptionalChainingExprSyntax.self)?.expression {
      return isAType(wrapped)
    }
    return written.is(DeclReferenceExprSyntax.self) || written.is(ArrayExprSyntax.self)
      || written.is(DictionaryExprSyntax.self) || written.is(TupleExprSyntax.self)
      || written.is(GenericSpecializationExprSyntax.self)
  }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    if !isWritten, let type = typeMade(by: node), lock(writtenAs: type) != nil {
      for argument in node.arguments { addTheType(of: argument.expression) }
    }
    return .visitChildren
  }

  override func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
    if lock(namedBy: node) != nil { add(node.genericArgumentClause) }
    return .visitChildren
  }

  override func visit(_ node: MemberTypeSyntax) -> SyntaxVisitorContinueKind {
    if lock(namedBy: node) != nil { add(node.genericArgumentClause) }
    return .visitChildren
  }

  override func visit(_ node: GenericSpecializationExprSyntax) -> SyntaxVisitorContinueKind {
    if lock(writtenAs: node.expression) != nil { add(node.genericArgumentClause) }
    return .visitChildren
  }
}

/// Each name that stands for a type in `node`, a type or an expression that names one (`[Value]` of `[Value]()`); of
/// `Kite.Value` the first.
private func namesOfTypes(in node: some SyntaxProtocol) -> [String] {
  let reader = NamesOfTypes(viewMode: .sourceAccurate)
  reader.walk(node)
  return reader.names
}

private final class NamesOfTypes: SyntaxVisitor {
  private(set) var names: [String] = []

  override func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
    if let name = node.name.identifier?.name { names.append(name) }
    return .visitChildren
  }

  override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
    if !isAMember(node), let name = node.baseName.identifier?.name { names.append(name) }
    return .visitChildren
  }

  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}

private final class PlacesOfLocks: SyntaxVisitor {
  private(set) var places: [PlaceOfALock] = []
  private let converter: SourceLocationConverter

  init(converter: SourceLocationConverter) {
    self.converter = converter
    super.init(viewMode: .sourceAccurate)
  }

  /// `import struct Synchronization.Mutex` too.
  override func visit(_: ImportDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

  override func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
    if let lock = lock(namedBy: node) { add(lock, namedAt: Syntax(node)) }
    return .visitChildren
  }

  override func visit(_ node: MemberTypeSyntax) -> SyntaxVisitorContinueKind {
    if let lock = lock(namedBy: node) { add(lock, namedAt: Syntax(node)) }
    return .visitChildren
  }

  override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
    if let lock = lock(namedBy: node) { add(lock, namedAt: Syntax(node)) }
    return .visitChildren
  }

  private func add(_ lock: String, namedAt node: Syntax) {
    let place = place(of: node, naming: lock)
    guard let known = places.firstIndex(where: { $0.id == place.id }) else {
      places.append(place)
      return
    }
    if !places[known].locks.contains(lock) { places[known].locks.append(lock) }
    places[known].givenTo += place.givenTo
  }

  /// The parameter or the declaration the lock is named in, or the call where a statement makes one.
  private func place(of node: Syntax, naming lock: String) -> PlaceOfALock {
    var givenTo: [GivenTo] = []
    func made(_ kind: PlaceOfALock.Kind, at place: Syntax, from first: Syntax? = nil)
      -> PlaceOfALock
    {
      let start = (first ?? place).positionAfterSkippingLeadingTrivia
      return PlaceOfALock(
        id: place.id, kind: kind, line: converter.location(for: start).line, locks: [lock],
        givenTo: [givenTo])
    }
    func made(_ variable: VariableDeclSyntax, _ binding: PatternBindingSyntax) -> PlaceOfALock {
      // below the attributes that have a line of their own, where its exception stands
      let first = variable.modifiers.first.map { Syntax($0) } ?? Syntax(variable.bindingSpecifier)
      return made(
        .variable(variable, binding), at: Syntax(binding),
        from: variable.bindings.first?.id == binding.id ? first : nil)
    }
    func made(byTheBodyOf declaration: Syntax) -> PlaceOfALock {
      guard let (variable, binding) = variable(of: declaration) else {
        return made(.declaration(name: nameOfDeclaration(declaration)), at: declaration)
      }
      return made(variable, binding)
    }
    // the call is told apart by its name with its type arguments, which may name a lock too
    var call = node
    var isInAStatement = false
    var above = node.parent
    while let here = above {
      if isInAStatement {
        if here.is(ClosureExprSyntax.self) || here.is(DeclSyntax.self) { break }
      } else {
        if let (variable, binding) = variable(of: here) {
          return declaration(thatGives: lock, madeIn: Syntax(variable)).map(made(byTheBodyOf:))
            ?? made(variable, binding)
        }
        if let kind = parameter(here) { return made(kind, at: here) }
        if let element = here.as(EnumCaseElementSyntax.self) {
          return made(.declaration(name: element.name.text), at: here)
        }
        if here.is(DeclSyntax.self) {
          return made(.declaration(name: nameOfDeclaration(here)), at: here)
        }
        if here.is(GenericSpecializationExprSyntax.self) { call = here }
        isInAStatement = here.is(CodeBlockItemSyntax.self)
      }
      givenTo += whatIsGivenALock(by: here)
      above = here.parent
    }
    return declaration(thatGives: lock, madeIn: node).map(made(byTheBodyOf:))
      ?? made(.call, at: call)
  }

  /// The variable of a binding, or of an attribute's declaration.
  private func variable(of node: Syntax) -> (VariableDeclSyntax, PatternBindingSyntax)? {
    if let binding = node.as(PatternBindingSyntax.self) {
      return binding.parent?.parent?.as(VariableDeclSyntax.self).map { ($0, binding) }
    }
    let variable = node.as(VariableDeclSyntax.self)
    return variable?.bindings.first.flatMap { first in variable.map { ($0, first) } }
  }

  private func parameter(_ node: Syntax) -> PlaceOfALock.Kind? {
    if let parameter = node.as(ClosureParameterSyntax.self) {
      return .parameter(
        label: "", name: (parameter.secondName ?? parameter.firstName).text, function: nil)
    }
    guard let parameter = node.as(FunctionParameterSyntax.self) else { return nil }
    let owner = parameter.parent?.parent?.parent?.parent
    return .parameter(
      label: parameter.firstName.text, name: (parameter.secondName ?? parameter.firstName).text,
      function: owner?.as(FunctionDeclSyntax.self)?.name.text
        ?? (owner?.is(InitializerDeclSyntax.self) == true ? typeAround(parameter) : nil))
  }

  /// The declaration in whose body a lock is made that the declaration itself names, so that the two are one: a function or
  /// a getter that returns it, and a variable that a closure called at once, or an `if`, gives it.
  private func declaration(thatGives lock: String, madeIn node: Syntax) -> Syntax? {
    func names(_ type: (some SyntaxProtocol)?) -> Bool {
      type?.tokens(viewMode: .sourceAccurate).contains {
        $0.identifier.map { isTheSameLock($0.name, lock) } == true
      } == true
    }
    var isInABody = false
    var above = node.parent
    while let here = above {
      if let function = here.as(FunctionDeclSyntax.self) {
        return names(function.signature.returnClause) ? here : nil
      }
      if let binding = here.as(PatternBindingSyntax.self) {
        return !isInABody || names(binding.typeAnnotation) ? here : nil
      }
      if let closure = here.as(ClosureExprSyntax.self) {
        guard closure.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.id == closure.id
        else { return nil }
        isInABody = true
      } else if here.is(AccessorBlockSyntax.self) {
        isInABody = true
      } else if here.is(DeclSyntax.self), !here.is(AccessorDeclSyntax.self),
        !here.is(IfConfigDeclSyntax.self)
      {
        return nil
      }
      above = here.parent
    }
    return nil
  }

  private func nameOfDeclaration(_ node: Syntax) -> String {
    if let named = node.asProtocol((any NamedDeclSyntax).self) { return named.name.text }
    if let extended = node.as(ExtensionDeclSyntax.self) {
      return "an extension of \(extended.extendedType.trimmedDescription)"
    }
    return node.is(InitializerDeclSyntax.self) ? "init" : "a subscript or a macro"
  }

  private func whatIsGivenALock(by node: Syntax) -> [GivenTo] {
    if let argument = node.as(LabeledExprSyntax.self) {
      let around = argument.parent?.parent
      if let element = around?.as(SubscriptCallExprSyntax.self) {
        return [heldBy(element.calledExpression)].compactMap(\.self)
      }
      guard let call = around?.as(FunctionCallExprSyntax.self) else { return [] }
      let given = GivenTo.argument(
        label: argument.label?.identifier?.name ?? "_", called: nameCalled(call.calledExpression))
      let receiver = call.calledExpression.as(MemberAccessExprSyntax.self)?.base.flatMap(heldBy)
      return [given] + [receiver].compactMap(\.self)
    }
    guard let sequence = node.as(SequenceExprSyntax.self)?.elements, let target = sequence.first,
      sequence.contains(where: { $0.is(AssignmentExprSyntax.self) })
    else { return [] }
    let targets = target.as(TupleExprSyntax.self)?.elements.map(\.expression) ?? [target]
    return targets.compactMap { target in
      if let element = target.as(SubscriptCallExprSyntax.self) {
        return heldBy(element.calledExpression)
      }
      return nameWritten(target).map { .assigned(name: $0, of: $1) }
    }
  }

  private func heldBy(_ value: ExprSyntax) -> GivenTo? {
    nameWritten(value).map { .held(name: $0, of: $1) }
  }

  private func nameWritten(_ value: ExprSyntax) -> (String, HolderOfAName)? {
    if let name = value.as(DeclReferenceExprSyntax.self)?.baseName.identifier?.name {
      return (name, .typeAround(typeAround(value)))
    }
    guard let member = value.as(MemberAccessExprSyntax.self),
      let name = member.declName.baseName.identifier?.name
    else { return nil }
    let isOwn = ["self", "Self"].contains(member.base?.trimmedDescription)
    return (name, isOwn ? .typeAround(typeAround(value)) : .anotherValue)
  }

  /// `Box` of `Box(…)`, `Box<Int>(…)` and `Box.init(…)`, `fill` of `kite.fill(…)`; nil of `self.init(…)` and `.init(…)`.
  private func nameCalled(_ called: ExprSyntax) -> String? {
    if let specialized = called.as(GenericSpecializationExprSyntax.self) {
      return nameCalled(specialized.expression)
    }
    if let member = called.as(MemberAccessExprSyntax.self) {
      if member.declName.baseName.text != "init" {
        return member.declName.baseName.identifier?.name
      }
      let base = member.base?.trimmedDescription
      return ["self", "super", "Self"].contains(base) ? nil : member.base.flatMap(nameCalled)
    }
    return called.as(DeclReferenceExprSyntax.self)?.baseName.identifier?.name
  }
}

/// The name of the type whose declaration or extension is the nearest around the node.
private func typeAround(_ node: some SyntaxProtocol) -> String? {
  var above = node.parent
  while let here = above {
    if let extended = here.as(ExtensionDeclSyntax.self)?.extendedType {
      return extended.as(MemberTypeSyntax.self)?.name.identifier?.name
        ?? extended.as(IdentifierTypeSyntax.self)?.name.identifier?.name
    }
    if here.asProtocol((any DeclGroupSyntax).self) != nil {
      return here.asProtocol((any NamedDeclSyntax).self)?.name.identifier?.name
    }
    above = here.parent
  }
  return nil
}
