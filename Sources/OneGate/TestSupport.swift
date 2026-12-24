import Foundation

/// Those of `files`, Swift files of `repository`, that are of a target which tests alone are built of, and that name
/// `fatalError`, by the name of that target: SwiftPM is asked only of a package that holds one that does.
func filesOfTestSupport(
  among files: [String], repository: String
) throws -> [String: String] {
  let packages = Set(
    files.filter { ($0 as NSString).lastPathComponent == "Package.swift" }.map(folderHolding))
  let naming = try fromEachText(files, in: repository) { $1.contains("fatalError") }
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
