import Foundation
import SwiftSyntax

/// Where the error of a mend in test support goes, and what it is.
let whereAnErrorIsThrown =
  "in a function that throws, which the test calls by try, and once in the target struct WrongInATest: Error, "
  + "CustomStringConvertible { let description: String }"

/// Whether the function around the node may be one that something else has not throw, by which no error can leave it: it does
/// not throw, and its type names what it takes its shape from, or is extended, so that another file may.
func mayBeHeldToNotThrow(_ node: some SyntaxProtocol) -> Bool {
  var above = node.parent
  while let here = above {
    if here.as(FunctionDeclSyntax.self)?.signature.effectSpecifiers?.throwsClause != nil
      || here.as(InitializerDeclSyntax.self)?.signature.effectSpecifiers?.throwsClause != nil
      || here.as(AccessorDeclSyntax.self)?.effectSpecifiers?.throwsClause != nil
    {
      return false
    }
    if here.is(ExtensionDeclSyntax.self) { return true }
    if let type = here.asProtocol((any DeclGroupSyntax).self) {
      return type.inheritanceClause != nil
    }
    above = here.parent
  }
  return false
}

/// Those of `files`, Swift files of `repository`, that are of a target which tests alone are built of, and that name
/// `fatalError`, `assert` or `assertionFailure`, by the name of that target: SwiftPM is asked only of a package that holds one that does.
func filesOfTestSupport(
  among files: [String], repository: String
) throws -> [String: String] {
  let packages = Set(
    files.filter { ($0 as NSString).lastPathComponent == "Package.swift" }.map(folderHolding))
  let naming = try fromEachText(files, in: repository) { $1.contains(/fatalError|assert/) }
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
