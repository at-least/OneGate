import Foundation
import SwiftSyntax

/// The mend of a stop in test support: the throw that says the same, by which the one test fails and the others go on.
func mendByAnError(of stop: Stop) -> String {
  mendInPlace(
    of: stop, by: stop.thrown(as: "WrongInATest"), short: "throw WrongInATest(description: …)",
    told:
      ", in a function that throws (a getter is written get throws { … }), which the test calls by try, and once in "
      + "the target struct WrongInATest: Error, CustomStringConvertible { let description: String }"
  )
}

/// The mend that has `ending` stand where the stop does, given as `short` where it is of several lines, and `told` of it.
func mendInPlace(of stop: Stop, by ending: String, short: String, told: String = "") -> String {
  let isCut = ending.contains("\n")
  return
    "write "
    + (isCut ? (stop.held == nil ? short : "guard … else { \(short) }") : ending)
    + " in place of it"
    + (stop.stopsWhatFollows
      ? ", and delete the statements after it, which never run and which the compiler then warns of"
      : "")
    + told
    + (stop.isAStatement
      ? ""
      : "; it is a statement of its own, so the expression that holds this one is written as an if first")
    + (isCut ? "; each … in it is what stands there now, in its order" : "")
    + (stop.saysWhy
      ? ""
      : "; \(isCut ? "for the message, which is not given, write" : "in place of … write") what was found broken")
}

/// Whether an error thrown where the node stands may leave by the function around it, that being made to throw where it
/// does not yet. None leaves what is no function's: a closure, as nothing here tells whether it may throw, the value of a
/// stored variable or of a parameter's default, a `defer`, a `deinit`, an attribute and a setter; nor one that is held to its type, as
/// `throws(KiteError)`, or to what it is given, by `rethrows`; nor one that something else may have not throw.
func anErrorMayLeave(_ node: some SyntaxProtocol) -> Bool {
  func mayThrow(_ declaration: some SyntaxProtocol, _ effects: ThrowsClauseSyntax?) -> Bool {
    guard let effects else { return !mayBeHeldToNotThrow(declaration) }
    return effects.throwsSpecifier.tokenKind == .keyword(.throws)
      && ["any Error", "any Swift.Error", nil].contains(effects.type?.trimmedDescription)
  }
  var above = node.parent
  while let here = above {
    if let function = here.as(FunctionDeclSyntax.self) {
      return mayThrow(function, function.signature.effectSpecifiers?.throwsClause)
    }
    if let made = here.as(InitializerDeclSyntax.self) {
      return mayThrow(made, made.signature.effectSpecifiers?.throwsClause)
    }
    if let accessor = here.as(AccessorDeclSyntax.self) {
      return accessor.accessorSpecifier.tokenKind == .keyword(.get)
        && mayThrow(accessor, accessor.effectSpecifiers?.throwsClause)
    }
    if here.is(AccessorBlockSyntax.self) { return mayThrow(here, nil) }
    if here.is(ClosureExprSyntax.self) || here.is(FunctionParameterSyntax.self)
      || here.is(EnumCaseParameterSyntax.self) || here.is(DeferStmtSyntax.self)
      || here.is(DeinitializerDeclSyntax.self) || here.is(AttributeSyntax.self)
      || here.is(MemberBlockSyntax.self)
      || here.as(DoStmtSyntax.self)?.throwsClause != nil
    {
      return false
    }
    above = here.parent
  }
  return false
}

/// Whether something else may have the function not throw: its type names what it takes its shape from, or is extended,
/// so that another file may. `Sendable` and a `~Copyable` ask for no function, and none is met by a `private` one.
private func mayBeHeldToNotThrow(_ function: some SyntaxProtocol) -> Bool {
  var above: Syntax? = Syntax(function)
  while let here = above {
    // one within another's body is that one's alone
    if here.is(CodeBlockItemSyntax.self) { return false }
    if here.is(ExtensionDeclSyntax.self) { return true }
    if let type = here.asProtocol((any DeclGroupSyntax).self) {
      return type.inheritanceClause?.inheritedTypes.contains { !asksForNoFunction($0.type) } == true
    }
    let modifiers = here.asProtocol((any WithModifiersSyntax).self)?.modifiers
    if modifiers?.contains(where: { $0.name.text == "private" && $0.detail == nil }) == true {
      return false
    }
    above = here.parent
  }
  return false
}

private func asksForNoFunction(_ type: TypeSyntax) -> Bool {
  if type.is(SuppressedTypeSyntax.self) { return true }
  let named = type.as(AttributedTypeSyntax.self)?.baseType ?? type
  return ["Sendable", "Swift.Sendable"].contains(named.trimmedDescription)
}

/// Those of `files`, Swift files of `repository`, that are of a target which tests alone are built of, and that name a stop
/// or a host, as the rules on test support ask of, by the name of that target: SwiftPM is asked only of a package that
/// holds one that does.
func filesOfTestSupport(
  among files: [String], repository: String
) throws -> [String: String] {
  let packages = Set(
    files.filter { ($0 as NSString).lastPathComponent == "Package.swift" }.map(folderHolding))
  let naming = try fromEachText(files, in: repository) {
    $1.contains(/fatalError|precondition|assert|\bhostName\b|\bHost\b/)
  }
  let asked = zip(files, naming).filter { $1 == true && !$0.hasSuffix("Package.swift") }.map(\.0)
  let held = Dictionary(grouping: asked) { file -> String? in
    var folder = folderHolding(file)
    while !packages.contains(folder), !folder.isEmpty { folder = folderHolding(folder) }
    return packages.contains(folder) ? folder : nil
  }
  var found: [String: String] = [:]
  for (folder, files) in held {
    guard let folder else { continue }
    let package = try SwiftPackage.described(
      in: folder.isEmpty ? repository : "\(repository)/\(folder)", withEveryTrait: true)
    let names = package.targetsOfTestsAlone
    for target in package.targets where names.contains(target.name) {
      let within = (folder.isEmpty ? "" : "\(folder)/") + target.path
      for source in target.sources where files.contains("\(within)/\(source)") {
        found["\(within)/\(source)"] = target.name
      }
    }
  }
  return found
}

extension SwiftPackage {
  /// The targets that a test's process holds and no other: some target depends on each, and each that does is a test's or
  /// one of these. A program is none, as it is a process of its own, nor is what only a program is built of; and what a
  /// product gives may be of another package's program. Of a package that gives no product and has no program nothing is
  /// said, as there what is tested has tests alone depend on it too.
  var targetsOfTestsAlone: Set<String> {
    let given = Set(products.flatMap(\.targets))
    if given.isEmpty, !targets.contains(where: { $0.type == "executable" }) { return [] }
    let tests = Set(targets.filter { $0.type == "test" }.map(\.name))
    var found = Set(targets.filter { $0.type == "library" && !given.contains($0.name) }.map(\.name))
    while true {
      let left = found.filter { name in
        let takers = targets.filter { $0.targetDependencies?.contains(name) == true }.map(\.name)
        return !takers.isEmpty && takers.allSatisfy { tests.contains($0) || found.contains($0) }
      }
      if left == found { return found }
      found = left
    }
  }
}
