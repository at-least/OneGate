import SwiftSyntax

/// The words that tell of `error` as a user reads it and end the program, as the mends below write them.
private let tellsAndEnds = "FileHandle.standardError.write(Data(\"\\(error)\\n\".utf8)); exit(1)"

/// The function a main.swift is told to hold, by which an expression that throws gives its value or ends the program. It
/// is written for each: one that awaits stays on the actor of the call, as its work may use what that one owns.
private func functionToCopy(awaits: Bool) -> String {
  "@discardableResult func orEnd<Value>("
    + (awaits ? "isolation: isolated (any Actor)? = #isolation, " : "")
    + "_ work: () \(awaits ? "async " : "")throws -> Value) \(awaits ? "async " : "")-> Value "
    + "{ do { return try \(awaits ? "await " : "")work() } catch { \(tellsAndEnds) } }"
}

private let whatAUserSees =
  "ends the program as a crash: its user is shown \"Fatal error: Error raised at top level\" and a stack for what "
  + "the error says"

/// Each error that leaves the program's entry: the `main` of an `@main` type that throws, and in a main.swift a `try` or
/// a `throw` that no function, no closure and no `do` with a `catch` holds.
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
    return (
      line(of: main), "main() throws, and an error that it throws \(whatAUserSees)",
      "write @MainActor static func throwingMain\(signature) in place of \(modifiers) func main\(signature), and beside "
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
  // a try covers what stands after it in its row of operators too
  let row = node.parent?.as(ExprListSyntax.self)?.drop { $0.id != node.id }.map(Syntax.init)
  let covered = row ?? [node]
  let text = onOneLine(covered.map(\.description).joined())
  let awaits = covered.contains { part in
    part.tokens(viewMode: .sourceAccurate).contains { $0.tokenKind == .keyword(.await) }
  }
  return
    "write \(awaits ? "await " : "")orEnd({ \(text.text) }) in place of \(text.text), with import Foundation and once in "
    + "the file \(functionToCopy(awaits: awaits))"
    + (text.isCut ? "; … is the try and all that it covers, as it stands now" : "")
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
    guard node.questionOrExclamationMark == nil else { return .visitChildren }
    found.append(Syntax(node))
    return .skipChildren
  }
}
