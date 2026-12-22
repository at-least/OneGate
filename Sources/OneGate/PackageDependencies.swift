import Foundation
import SwiftParser
import SwiftSyntax

/// A Swift package as `swift package describe` tells it, as far as it says what a target is built of.
struct SwiftPackage: Decodable {
  struct Target: Decodable {
    let name: String
    /// The name its module is imported by.
    let c99name: String
    let type: String
    let moduleType: String
    let path: String
    let sources: [String]
    let targetDependencies: [String]?
    let productDependencies: [String]?

    /// Whether a target that depends on this one does so to import it: a program is there to be started, a macro is
    /// named by its declaration and a plugin is run, and what a binary's module is called stands in no source.
    var isThereToBeImported: Bool { ["library", "system-target", "test"].contains(type) }
  }
  struct Product: Decodable {
    let name: String
    let targets: [String]
  }
  struct Dependency: Decodable {
    let type: String
    let path: String?
  }
  let path: String
  let targets: [Target]
  let products: [Product]
  let dependencies: [Dependency]

  /// The package in `folder`, of which nothing is resolved or fetched, and in which nothing is written. A dependency
  /// under a trait is among a target's only where the trait is on: by default, or with every one.
  static func described(in folder: String, withEveryTrait: Bool) throws -> SwiftPackage {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try inFolder { scratch in
      let words =
        ["swift", "package", "--scratch-path", scratch]
        + (withEveryTrait ? ["--enable-all-traits"] : []) + ["describe", "--type", "json"]
      return try decoder.decode(SwiftPackage.self, from: Data(try answer(words, in: folder).utf8))
    }
  }
}

/// Refuses a target of the packages of `manifests` that imports what it does not depend on, or depends on what none of
/// its files imports. SwiftPM says nothing of either. A package that cannot be judged is refused beside what the others
/// are refused for.
func refuseDependenciesOffTheImports(_ manifests: [String], repository: String) throws {
  var off: [String] = []
  var notJudged: [String] = []
  for manifest in manifests {
    do {
      off += try dependenciesOffTheImports(ofPackage: manifest, repository: repository)
        .map { "\(manifest): \($0)" }
    } catch let refused as Refused {
      try refuseIfInterrupted()
      notJudged.append(
        "\(manifest): what its targets depend on is not judged, as SwiftPM did not answer: \(refused)"
      )
    }
  }
  if !off.isEmpty {
    off.append(
      "a target's dependencies are what its files import, no more and no less. SwiftPM orders a build by them alone: an "
        + "import they do not name is found where something else had its module built in time, and is no such module "
        + "where nothing had. Where no file of a target imports what it needs (code a plugin writes does), one of its "
        + "files imports it too")
  }
  let refused = (off.isEmpty ? [] : [off.joined(separator: "\n")]) + notJudged
  if !refused.isEmpty { throw Refused(refused.joined(separator: "\n\n")) }
}

/// Each import of the package of `manifest`, a path in `repository`, that its target does not depend on, and each
/// dependency no file of its target imports, with the mend of each, by the targets' names.
func dependenciesOffTheImports(ofPackage manifest: String, repository: String) throws -> [String] {
  let within = (manifest as NSString).deletingLastPathComponent
  let folder = within.isEmpty ? repository : "\(repository)/\(within)"
  let package = try SwiftPackage.described(in: folder, withEveryTrait: true)
  // SwiftPM itself has a snippet depend on every library of the package
  let targets = package.targets.filter { $0.type != "snippet" }.sorted { $0.name < $1.name }
  let own = try targets.map { (target: $0, modules: try modules(of: $0, inPackage: folder)) }
  let swiftTargets = targets.filter { $0.moduleType == "SwiftTarget" }
  let imports = try importsOfTargets(
    swiftTargets, inPackage: within.isEmpty ? "" : "\(within)/", repository: repository)
  let hasConditions =
    try textInUTF8(ofFile: "\(repository)/\(manifest)")?.contains(/(?m)^\s*#if\s/) ?? false

  func judged(_ index: Int, by products: [ProductTaken]) -> OffTheImports {
    offTheImports(
      swiftTargets[index], imports: imports[index], own: own, products: products,
      manifestHasConditions: hasConditions)
  }
  let byItsOwnTargets = swiftTargets.indices.map { judged($0, by: []) }
  guard !package.dependencies.isEmpty,
    let why = whyItsPackagesAreResolved(swiftTargets, imports: imports, found: byItsOwnTargets)
  else { return byItsOwnTargets.flatMap(\.told) }

  return try inACopy(ofPackage: folder, resolvedAs: why) { copy in
    let resolved = try PackageResolved.forThePackage(in: copy)
    let taken = try resolved.dependencies.flatMap { try $0.products(takenBy: nil) }
    let found = swiftTargets.indices.map { judged($0, by: taken) }
    if found.allSatisfy(\.toDelete.isEmpty) { return found.flatMap(\.told) }
    // what a target imports may reach it only through what it is told to delete, from a package only another one takes
    let all = try taken + resolved.takenByOthersAlone().flatMap { try $0.products(takenBy: $1) }
    return found.indices.flatMap {
      (found[$0].toDelete.isEmpty ? found[$0] : judged($0, by: all)).told
    }
  }
}

/// Why the modules of the products a package takes are to be known, nil where each product is imported by its own name,
/// as most are, and every target's own dependencies are imported: SwiftPM tells a product's modules only of a package it
/// has resolved.
private func whyItsPackagesAreResolved(
  _ targets: [SwiftPackage.Target], imports: [ImportsOfTarget], found: [OffTheImports]
) -> String? {
  let named = Set(targets.flatMap { $0.productDependencies ?? [] }.map(moduleName(ofProduct:)))
  for (target, imports) in zip(targets, imports) {
    let products = target.productDependencies ?? []
    if let product = products.first(where: { imports.places[moduleName(ofProduct: $0)] == nil }) {
      return
        "target \(target.name) depends on the product \(product) and imports no module of that name"
    }
    let declared = Set(products.map(moduleName(ofProduct:)))
    if let module = imports.places.keys.sorted().first(where: {
      named.contains($0) && !declared.contains($0)
    }) {
      return "target \(target.name) imports \(module), a product another target depends on"
    }
  }
  guard let index = found.firstIndex(where: { !$0.toDelete.isEmpty }) else { return nil }
  return
    "target \(targets[index].name) depends on a target none of its files imports, which may be what brings it a "
    + "module it does import"
}

/// What a target imports and does not depend on, and what it depends on and does not import, each with its mend.
private struct OffTheImports {
  var toAdd: [String] = []
  var toDelete: [String] = []

  var told: [String] { toAdd + toDelete }
}

/// `products` are those whose modules are known: none of a product they lack is told.
private func offTheImports(
  _ target: SwiftPackage.Target, imports: ImportsOfTarget,
  own: [(target: SwiftPackage.Target, modules: [String])], products: [ProductTaken],
  manifestHasConditions: Bool
) -> OffTheImports {
  let productNames = target.productDependencies ?? []
  let ownOnes = own.filter { target.targetDependencies?.contains($0.target.name) == true }
  let productsOfIt = products.filter { $0.takenBy == nil && productNames.contains($0.name) }
  let notKnown = productNames.filter { name in !productsOfIt.contains { $0.name == name } }
  let declared = Set(
    [target.c99name] + ownOnes.flatMap(\.modules) + productsOfIt.flatMap(\.modules)
      + notKnown.map(moduleName(ofProduct:)))

  var off = OffTheImports()
  for module in imports.places.keys.sorted() where !declared.contains(module) {
    var mend: String
    let underACondition: String
    if let found = own.first(where: { $0.modules.contains(module) })?.target {
      mend = "add \"\(found.name)\" to its dependencies"
      underACondition = ".target(name: \"\(found.name)\", condition: .when(platforms: [.macOS]))"
    } else if let found = products.filter({ $0.modules.contains(module) }).min(by: isTakenBefore) {
      mend = "add \(found.written) to its dependencies"
      if let other = found.takenBy {
        mend +=
          " and the package \(found.package) (\(found.location)) to the package's, as the package \(other) has it in its own"
      }
      underACondition =
        ".product(name: \"\(found.name)\", package: \"\(found.package)\", condition: .when(platforms: [.macOS]))"
    } else {
      continue
    }
    if manifestHasConditions {
      mend +=
        "; where an #if of the manifest gives it to another system alone, write \(underACondition) there, with the "
        + "systems it is for and in no #if, so that each system reads it"
    }
    off.toAdd.append(
      "target \(target.name) imports \(module) (\(imports.places[module] ?? "")) and does not depend on it: \(mend)"
    )
  }

  // a file that is no text in UTF-8 may import any of them, and is refused by the rules on Swift's syntax
  guard imports.areWhole else { return off }
  func nothingImports(_ modules: [String]) -> Bool {
    !modules.contains { imports.places[$0] != nil }
  }
  func told(_ dependency: String, of modules: [String], delete written: String) -> String {
    "target \(target.name) depends on \(dependency), and none of its files imports "
      + "\(modules.sorted().joined(separator: " or ")): delete \(written) from its dependencies"
  }
  off.toDelete =
    ownOnes.filter { $0.target.isThereToBeImported && nothingImports($0.modules) }.map {
      told("the target \($0.target.name)", of: $0.modules, delete: "\"\($0.target.name)\"")
    }
    + productsOfIt.filter {
      $0.isThereToBeImported && nothingImports($0.modules + $0.modulesOfNoProduct)
    }.map {
      told(
        "the product \($0.name) of the package \($0.package)", of: $0.modules, delete: $0.written)
    }
  return off
}

/// The modules a target is imported by: one of C is named by the module map it is written with, where it has one.
private func modules(
  of target: SwiftPackage.Target, inPackage folder: String
) throws -> [String] {
  guard ["ClangTarget", "SystemLibraryTarget"].contains(target.moduleType) else {
    return [target.c99name]
  }
  // describe does not tell which folder of a target holds its public headers
  let root = "\(folder)/\(target.path)"
  let maps = (FileManager.default.enumerator(atPath: root)?.compactMap { $0 as? String } ?? [])
    .filter { ($0 as NSString).lastPathComponent == "module.modulemap" }
  let named = try maps.sorted().flatMap {
    modulesDeclared(inMap: try textInUTF8(ofFile: "\(root)/\($0)") ?? "")
  }
  return named.isEmpty ? [target.c99name] : named
}

/// The modules a module map declares, without those inside another (`module zip { module io { … } }`).
private func modulesDeclared(inMap text: String) -> [String] {
  var depth = 0
  return text.split(whereSeparator: \.isNewline).compactMap { written in
    let line = written.prefix(upTo: written.firstRange(of: "//")?.lowerBound ?? written.endIndex)
    defer { depth += line.count { $0 == "{" } - line.count { $0 == "}" } }
    guard depth == 0 else { return nil }
    return line.firstMatch(of: /^\s*(?:framework\s+)?module\s+"?(\w+)/).map { String($0.1) }
  }
}

/// A product of a package that SwiftPM resolved.
private struct ProductTaken {
  let name: String
  let package: String
  let location: String
  /// The package that takes this one's, nil where the package judged does so itself.
  let takenBy: String?
  let modules: [String]
  /// Those its package holds in no product, so that a target that imports one can name no other entry for it.
  let modulesOfNoProduct: [String]
  /// Whether all it holds is.
  let isThereToBeImported: Bool

  var written: String { ".product(name: \"\(name)\", package: \"\(package)\")" }
}

/// Whether a target that needs a module both hold is told to depend on `one`: the package judged takes it itself, or it
/// brings fewer modules along.
private func isTakenBefore(_ one: ProductTaken, _ other: ProductTaken) -> Bool {
  (one.takenBy == nil ? 0 : 1, one.modules.count, one.name)
    < (other.takenBy == nil ? 0 : 1, other.modules.count, other.name)
}

/// A package as SwiftPM resolved it, and those it takes.
private struct PackageResolved: Decodable {
  let identity: String
  let url: String
  let path: String
  let dependencies: [PackageResolved]

  /// SwiftPM writes the build folder and the Package.resolved of the package in `folder` for it.
  static func forThePackage(in folder: String) throws -> PackageResolved {
    let words = [
      "swift", "package", "--enable-all-traits", "show-dependencies", "--format", "json",
    ]
    return try JSONDecoder().decode(
      PackageResolved.self, from: Data(try answer(words, in: folder).utf8))
  }

  func products(takenBy other: String?) throws -> [ProductTaken] {
    let package = try SwiftPackage.described(in: path, withEveryTrait: true)
    let ofAProduct = Set(package.products.flatMap(\.targets))
    let ofNone = try package.targets.filter {
      !ofAProduct.contains($0.name) && $0.isThereToBeImported
    }
    .flatMap { try modules(of: $0, inPackage: path) }
    return try package.products.map { product in
      let targets = package.targets.filter { product.targets.contains($0.name) }
      let imported = targets.filter(\.isThereToBeImported)
      return ProductTaken(
        name: product.name, package: identity, location: url, takenBy: other,
        modules: try imported.flatMap { try modules(of: $0, inPackage: path) },
        modulesOfNoProduct: ofNone,
        isThereToBeImported: imported.count == targets.count)
    }
  }

  /// The packages that those this one takes take in turn and it does not itself, each once, with one that takes it.
  func takenByOthersAlone() -> [(package: PackageResolved, by: String)] {
    var seen = Set(dependencies.map(\.identity))
    var found: [(package: PackageResolved, by: String)] = []
    var left = dependencies[...]
    while let next = left.popFirst() {
      for package in next.dependencies where seen.insert(package.identity).inserted {
        found.append((package, next.identity))
        left.append(package)
      }
    }
    return found
  }
}

/// Gives `work` a copy of the package in `folder` for SwiftPM to resolve, which writes its build folder and its
/// Package.resolved beside the manifest. The manifest and the Package.resolved it has are copied, and of its build folder
/// what SwiftPM fetched, without which it asks each package's remote again. All else is a link: what the package holds,
/// and what stands beside each folder on the way to it, by which a manifest may name another package (`../words`). `why`
/// is what the packages are resolved for, told where SwiftPM does not answer. A path in the copy is told as the one it is
/// a copy of.
private func inACopy(
  ofPackage folder: String, resolvedAs why: String, _ work: (_ copy: String) throws -> [String]
) throws -> [String] {
  try inFolder { scratch in
    func withoutTheCopy(_ text: String) -> String {
      // macOS's temporary folder is a link, and SwiftPM names it by both its paths
      text.replacingOccurrences(of: "/private\(scratch)", with: "")
        .replacingOccurrences(of: scratch, with: "")
    }
    func link(_ names: [String], in original: String) throws {
      for name in names {
        try FileManager.default.createSymbolicLink(
          atPath: "\(scratch)\(original)/\(name)", withDestinationPath: "\(original)/\(name)")
      }
    }
    var at = ""
    for next in URL(fileURLWithPath: folder).standardizedFileURL.pathComponents.dropFirst() {
      // of a folder this user may pass through and not list, SwiftPM says which package it then does not find
      if FileManager.default.isReadableFile(atPath: "\(at)/") {
        let beside = try FileManager.default.contentsOfDirectory(atPath: "\(at)/")
        try link(beside.filter { $0 != next }, in: at)
      }
      at += "/\(next)"
      try FileManager.default.createDirectory(
        atPath: "\(scratch)\(at)", withIntermediateDirectories: false)
    }
    let written = ["Package.swift", "Package.resolved"]
    let held = try FileManager.default.contentsOfDirectory(atPath: at)
    try link(held.filter { !written.contains($0) && $0 != ".build" }, in: at)
    for name in held where written.contains(name) {
      try bytes(ofFile: "\(at)/\(name)").write(to: URL(fileURLWithPath: "\(scratch)\(at)/\(name)"))
    }
    let build = "\(at)/.build"
    let fetched = ["workspace-state.json", "checkouts", "artifacts"].filter {
      FileManager.default.fileExists(atPath: "\(build)/\($0)")
    }
    try FileManager.default.createDirectory(
      atPath: "\(scratch)\(build)", withIntermediateDirectories: false)
    for name in fetched {
      try FileManager.default.copyItem(
        atPath: "\(build)/\(name)", toPath: "\(scratch)\(build)/\(name)")
    }
    do {
      return try work("\(scratch)\(at)").map(withoutTheCopy)
    } catch let refused as Refused {
      try refuseIfInterrupted()
      throw Refused(
        "\(why), so SwiftPM was asked to resolve the packages it takes, which tells the modules of their products: "
          + withoutTheCopy(refused.description))
    }
  }
}

/// The name a product's module is imported by where it is the product's own, as most are: what no identifier holds is
/// an underscore there.
private func moduleName(ofProduct product: String) -> String {
  String(product.map { $0.isLetter || $0.isNumber ? $0 : "_" })
}

private struct ImportsOfTarget {
  /// The first place each module is imported at, as `file:line`.
  var places: [String: String] = [:]
  /// Whether every file of the target was text to read them in.
  var areWhole = true
}

/// What the files of each of `targets` import, in every clause of an `#if`, whichever is built. `package` is what the
/// path of its folder in `repository` starts a file's with.
private func importsOfTargets(
  _ targets: [SwiftPackage.Target], inPackage package: String, repository: String
) throws -> [ImportsOfTarget] {
  let files = targets.enumerated().flatMap { index, target in
    target.sources.sorted().map { (target: index, path: "\(package)\(target.path)/\($0)") }
  }
  let found = try fromEachText(files.map(\.path), in: repository) { _, text in
    let tree = Parser.parse(source: text)
    let imports = Imports(tree: tree)
    imports.walk(tree)
    return imports.found
  }
  var imports = targets.map { _ in ImportsOfTarget() }
  for (file, found) in zip(files, found) {
    guard let found else {
      imports[file.target].areWhole = false
      continue
    }
    for each in found where imports[file.target].places[each.module] == nil {
      imports[file.target].places[each.module] = "\(file.path):\(each.line)"
    }
  }
  return imports
}

private final class Imports: SyntaxVisitor {
  private(set) var found: [(module: String, line: Int)] = []
  private let converter: SourceLocationConverter

  init(tree: SourceFileSyntax) {
    converter = SourceLocationConverter(fileName: "", tree: tree)
    super.init(viewMode: .sourceAccurate)
  }

  override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
    if let module = node.path.first?.name.identifier?.name {
      found.append(
        (module, converter.location(for: node.positionAfterSkippingLeadingTrivia).line))
    }
    return .skipChildren
  }
}
