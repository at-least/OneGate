import SwiftSyntax

/// The words that tell of `error` as a user reads it and end the program, as the mends below write them.
private let tellsAndEnds = "FileHandle.standardError.write(Data(\"\\(error)\\n\".utf8)); exit(1)"

/// The function a main.swift is told to hold, by which an expression that throws gives its value or ends the program. It
/// is written for each: one that awaits stays on the actor of the call, as its work may use what that one owns.
private func functionToCopy(awaits: Bool) -> String {
  "@discardableResult func orEnd<Value: ~Copyable>("
    + (awaits ? "isolation: isolated (any Actor)? = #isolation, " : "")
    + "_ work: () \(awaits ? "async " : "")throws -> Value) \(awaits ? "async " : "")-> Value "
    + "{ do { return try \(awaits ? "await " : "")work() } catch { \(tellsAndEnds) } }"
}

private let whatAUserSees =
  "ends the program as a crash: its user is shown \"Fatal error: Error raised at top level\" and a stack for what "
  + "the error says"

/// Each error that leaves the program's entry: the `main` of an `@main` type that throws, and where `isMain`, as the file's statements are the program, a `try` or a `throw` that no function, no closure and no `do` with a `catch` holds.
func errorsThatLeaveTheEntry(
  in tree: SourceFileSyntax, isMain: Bool, converter: SourceLocationConverter
) -> [FoundInSwift] {
  func line(of node: some SyntaxProtocol) -> Int {
    converter.location(for: node.positionAfterSkippingLeadingTrivia).line
  }
  let mains = mainsThatThrow(in: tree).map { main -> FoundInSwift in
    let isAsync = main.signature.effectSpecifiers?.asyncSpecifier != nil
    let (async, awaiting) = isAsync ? (" async", " await") : ("", "")
    let (modifiers, signature) = (
      main.modifiers.trimmedDescription, main.signature.trimmedDescription
    )
    // main() of the entry is the main actor's though nothing says so, and the function it now calls is not
    let saysWhose =
      named("MainActor", in: main.attributes) || named("concurrent", in: main.attributes)
      || main.modifiers.contains { $0.name.text == "nonisolated" }
    let attributes =
      main.attributes.isEmpty ? "" : "\(onOneLine(main.attributes).text) "
    return (
      line(of: main), "main() throws, and an error that it throws \(whatAUserSees)",
      "write \(saysWhose ? "" : "@MainActor ")\(attributes)\(modifiers) func throwingMain\(signature) in place of "
        + "\(attributes)\(modifiers) func main\(signature), and beside "
        + "it, with import Foundation, \(modifiers) func main()\(async) { do { try\(awaiting) throwingMain() } catch { "
        + "\(tellsAndEnds) } }"
    )
  }
  if !isMain { return mains }
  let reader = ThrownAtTheTop(viewMode: .sourceAccurate)
  reader.walk(tree)
  return mains
    + reader.found.map { node in
      (
        line(of: node),
        "\(node.is(ThrowStmtSyntax.self) ? "a throw" : "a try") at the top level \(whatAUserSees)",
        mend(of: node)
      )
    }
}

/// The `main` of each type of the file that is `@main`, in the type or in an extension of it, where it throws.
private func mainsThatThrow(in tree: SourceFileSyntax) -> [FunctionDeclSyntax] {
  let items = itemsOfTheFile(tree.statements)
  let entries = Set(
    items.compactMap { item -> String? in
      guard let type = item.asProtocol((any DeclGroupSyntax).self),
        named("main", in: type.attributes)
      else { return nil }
      return item.asProtocol((any NamedDeclSyntax).self)?.name.text
    })
  return items.flatMap { item -> [FunctionDeclSyntax] in
    let name =
      item.as(ExtensionDeclSyntax.self)?.extendedType.trimmedDescription
      ?? item.asProtocol((any NamedDeclSyntax).self)?.name.text
    guard let name, entries.contains(name),
      let type = item.asProtocol((any DeclGroupSyntax).self)
    else { return [] }
    return type.memberBlock.members.compactMap { $0.decl.as(FunctionDeclSyntax.self) }.filter {
      $0.name.text == "main" && $0.signature.parameterClause.parameters.isEmpty
        && $0.modifiers.contains { ["static", "class"].contains($0.name.text) }
        && $0.signature.effectSpecifiers?.throwsClause.map {
          $0.type?.trimmedDescription != "Never"
        }
          == true
    }
  }
}

private func mend(of node: Syntax) -> String {
  if let thrown = node.as(ThrowStmtSyntax.self) {
    let error = onOneLine(thrown.expression)
    return
      "write FileHandle.standardError.write(Data(\"\\(\(error.text))\\n\".utf8)); exit(1), with import Foundation"
      + (error.isCut ? "; … is what stands after throw now" : "")
  }
  if node.is(ForStmtSyntax.self) {
    return
      "write do { … } catch { \(tellsAndEnds) }, with import Foundation; … is the whole loop as it stands now"
  }
  // an unsafe before the try marks what the try covers, and goes into the closure with that
  let marked = node.parent?.is(UnsafeExprSyntax.self) == true ? node.parent : nil
  let first = marked ?? node
  // a try covers what stands after it in its row of operators too
  let row = first.parent?.as(ExprListSyntax.self)?.drop { $0.id != first.id }.map(Syntax.init)
  let covered = row ?? [first]
  // a comment at the line's end would take the end of the closure with it
  let old = onOneLine(
    (covered.dropLast() + covered.suffix(1).map { $0.with(\.trailingTrivia, []) })
      .map(\.description).joined())
  let new =
    marked == nil
    ? old.text
    : old.text.replacing(/^unsafe\s+try\b/, with: "try unsafe", maxReplacements: 1)
  let awaits = covered.contains(where: holdsAnAwait)
  return
    "write \(awaits ? "await " : "")orEnd({ \(new) }) in place of \(old.text), with import Foundation and once in "
    + "the file \(functionToCopy(awaits: awaits))"
    + (old.isCut ? "; … is the try and all that it covers, as it stands now" : "")
}

/// Whether the code awaits by itself: an `await` in a closure is of whoever calls that.
func holdsAnAwait(_ node: some SyntaxProtocol) -> Bool {
  let reader = AwaitsRead(viewMode: .sourceAccurate)
  reader.walk(node)
  return reader.isFound
}

private final class AwaitsRead: SyntaxVisitor {
  private(set) var isFound = false

  override func visit(_: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
    isFound = true
    return .skipChildren
  }
  override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
    if node.awaitKeyword != nil { isFound = true }
    return .visitChildren
  }
  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}

/// What throws at the top level of a main.swift.
private final class ThrownAtTheTop: SyntaxVisitor {
  private(set) var found: [Syntax] = []

  // what a function, a type or a closure holds is not of the top level
  override func visit(_: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: MemberBlockSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: AccessorBlockSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
  override func visit(_: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

  /// Its error is thrown where it is awaited, by a `try` of its own.
  override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
    node.modifiers.contains { $0.name.text == "async" } ? .skipChildren : .visitChildren
  }

  /// What its `catch` clauses do not take is not told from what they do; what they throw themselves leaves the file.
  override func visit(_ node: DoStmtSyntax) -> SyntaxVisitorContinueKind {
    if node.catchClauses.isEmpty { return .visitChildren }
    for clause in node.catchClauses { walk(clause.body) }
    return .skipChildren
  }

  override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
    guard node.tryKeyword != nil else { return .visitChildren }
    found.append(Syntax(node))
    // its mend holds the whole loop
    return .skipChildren
  }

  override func visit(_ node: ThrowStmtSyntax) -> SyntaxVisitorContinueKind {
    found.append(Syntax(node))
    return .skipChildren
  }

  override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
    guard node.questionOrExclamationMark == nil, !isTakenByAMarkedTry(node) else {
      return .visitChildren
    }
    found.append(Syntax(node))
    return .skipChildren
  }
}

/// Whether what the `try` throws goes no further than a `try?` or a `try!` of its own statement: one that stands around
/// it, or before it in its row of operators, as each covers all to its right (`try? f() + (try g())`). The first gives nil
/// for it, and the second ends the program by words of its own. What a closure throws is its caller's.
func isTakenByAMarkedTry(_ node: TryExprSyntax) -> Bool {
  var here = Syntax(node)
  while let above = here.parent, !above.is(CodeBlockItemSyntax.self),
    !above.is(MemberBlockItemSyntax.self), !above.is(ClosureExprSyntax.self)
  {
    if above.as(ExprSyntax.self).map(beginsWithAMarkedTry) == true { return true }
    let row = above.as(ExprListSyntax.self)
    if row?.prefix(while: { $0.id != here.id }).contains(where: beginsWithAMarkedTry) == true {
      return true
    }
    here = above
  }
  return false
}

private func beginsWithAMarkedTry(_ expression: ExprSyntax) -> Bool {
  if let marked = expression.as(UnsafeExprSyntax.self) {
    return beginsWithAMarkedTry(marked.expression)
  }
  return expression.as(TryExprSyntax.self)?.questionOrExclamationMark != nil
}
