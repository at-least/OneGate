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
  let modules = try package.modulesOfTargets(in: folder)
  let own = targets.map { (target: $0, modules: modules[$0.name] ?? []) }
  let swiftTargets = targets.filter { $0.moduleType == "SwiftTarget" }
  let imports = try importsOfTargets(
    swiftTargets, inPackage: within.isEmpty ? "" : "\(within)/", repository: repository)
  let hasConditions =
    try textInUTF8(ofFile: "\(repository)/\(manifest)")?.contains(/(?m)^\s*#if\s/) ?? false

  func judged(by products: [ProductTaken], entries: [String: [Manifest.Entry]]) -> [OffTheImports] {
    swiftTargets.indices.map { index in
      let target = swiftTargets[index]
      return offTheImports(
        target, imports: imports[index], own: own, products: products,
        productsOfIt: productsTaken(
          by: target, entries: entries[target.name] ?? [], among: products),
        manifestHasConditions: hasConditions)
    }
  }
  let byItsOwnTargets = judged(by: [], entries: [:])
  guard !package.dependencies.isEmpty,
    let why = whyItsPackagesAreResolved(swiftTargets, imports: imports, found: byItsOwnTargets)
  else { return byItsOwnTargets.flatMap(\.told) }

  return try inACopy(ofPackage: folder, resolvedAs: why) { copy in
    let resolved = try PackageResolved.forThePackage(in: copy)
    let entries = Dictionary(
      try Manifest.dumped(in: copy).targets.map { ($0.name, $0.dependencies) },
      uniquingKeysWith: { first, _ in first })
    let taken = try resolved.dependencies.flatMap {
      try $0.products(takenBy: nil, from: resolved.path)
    }
    let found = judged(by: taken, entries: entries)
    if found.allSatisfy(\.toDelete.isEmpty) { return found.flatMap(\.told) }
    // what a target imports may reach it only through what it or another is told to delete, from a package that only
    // another package takes
    let all =
      try taken
      + resolved.takenByOthersAlone().flatMap {
        try $0.products(takenBy: $1, from: resolved.path)
      }
    return judged(by: all, entries: entries).flatMap(\.told)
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
  productsOfIt: [ProductTaken], manifestHasConditions: Bool
) -> OffTheImports {
  let productNames = target.productDependencies ?? []
  let ownOnes = own.filter { target.targetDependencies?.contains($0.target.name) == true }
  let notKnown = productNames.filter { name in !productsOfIt.contains { $0.name == name } }
  let declared = Set(
    [target.c99name] + ownOnes.flatMap(\.modules) + productsOfIt.flatMap(\.modulesBrought)
      + notKnown.map(moduleName(ofProduct:)))

  var off = OffTheImports()
  for module in imports.places.keys.sorted() where !declared.contains(module) {
    var mend: String
    let underACondition: String
    if let found = own.first(where: { $0.modules.contains(module) })?.target {
      mend = "add \"\(found.name)\" to its dependencies"
      underACondition = ".target(name: \"\(found.name)\", condition: .when(platforms: [.macOS]))"
    } else if let found = products.filter({ $0.modulesBrought.contains(module) })
      .min(by: isTakenBefore)
    {
      mend = "add \(found.written) to its dependencies"
      if let entry = found.packageToAdd { mend += " and \(entry) to the package's" }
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
      $0.isThereToBeImported && nothingImports($0.modulesBrought)
    }.map {
      told(
        "the product \($0.name) of the package \($0.package)", of: $0.modules, delete: $0.written)
    }
  return off
}

extension SwiftPackage {
  /// The modules each target is imported by, by the target's name: one of C is named by the module map beside its public
  /// headers, and a system library by its own, where they have one. `folder` is the package's.
  fileprivate func modulesOfTargets(in folder: String) throws -> [String: [String]] {
    // describe does not tell which folder of a target holds its public headers
    let manifest =
      targets.contains { $0.moduleType == "ClangTarget" }
      ? try Manifest.dumped(in: folder).targets : []
    var modules: [String: [String]] = [:]
    for target in targets {
      let holder: String? =
        switch target.moduleType {
        case "ClangTarget":
          "\(target.path)/\(manifest.first { $0.name == target.name }?.publicHeadersPath ?? "include")"
        case "SystemLibraryTarget": target.path
        default: nil
        }
      let map = holder.map { "\(folder)/\($0)/module.modulemap" }
      var declared: [String] = []
      if let map, FileManager.default.fileExists(atPath: map) {
        // clang reads a comment in any encoding, and a name is ASCII
        declared = modulesDeclared(inMap: String(decoding: try bytes(ofFile: map), as: UTF8.self))
      }
      modules[target.name] = declared.isEmpty ? [target.c99name] : declared
    }
    return modules
  }

  /// The targets of this package that those named `first` are built of, themselves among them.
  fileprivate func targets(neededBy first: [String]) -> [Target] {
    var left = first
    var seen: Set<String> = []
    while let name = left.popLast() {
      guard seen.insert(name).inserted else { continue }
      left += targets.first { $0.name == name }?.targetDependencies ?? []
    }
    return targets.filter { seen.contains($0.name) }
  }
}

/// What a manifest says that `swift package describe` leaves out.
private struct Manifest: Decodable {
  struct Target: Decodable {
    let name: String
    let publicHeadersPath: String?
    let dependencies: [Entry]
  }
  /// An entry of a target's dependencies, all nil or empty where it names no product of a package it gives.
  struct Entry: Decodable {
    let product: String?
    let package: String?
    /// The name each module it renames is given, by its own.
    let aliases: [String: String]

    private enum Kind: CodingKey { case product }

    init(from decoder: any Decoder) throws {
      let entry = try decoder.container(keyedBy: Kind.self)
      guard entry.contains(.product) else {
        (product, package, aliases) = (nil, nil, [:])
        return
      }
      // [name, package, aliases, condition]
      var written = try entry.nestedUnkeyedContainer(forKey: .product)
      product = try written.decode(String.self)
      package = try written.decodeIfPresent(String.self)
      aliases = try written.decodeIfPresent([String: String].self) ?? [:]
    }
  }
  let targets: [Target]

  static func dumped(in folder: String) throws -> Manifest {
    try inFolder { scratch in
      let words = ["swift", "package", "--scratch-path", scratch, "dump-package"]
      return try JSONDecoder().decode(
        Manifest.self, from: Data(try answer(words, in: folder).utf8))
    }
  }
}

/// Those of `products` that `target` depends on, each with the names its entry gives its modules too. A product of a
/// name that several packages have is of the one its entry names.
private func productsTaken(
  by target: SwiftPackage.Target, entries: [Manifest.Entry], among products: [ProductTaken]
) -> [ProductTaken] {
  (target.productDependencies ?? []).flatMap { name -> [ProductTaken] in
    let named = products.filter { $0.packageToAdd == nil && $0.name == name }
    let ofIt = entries.filter { $0.product == name }
    let packages = Set(ofIt.compactMap { $0.package?.lowercased() })
    let ofThePackage = named.filter { packages.contains($0.package) }
    return (ofThePackage.isEmpty ? named : ofThePackage).map { product in
      var product = product
      product.modulesBrought += ofIt.flatMap(\.aliases)
        .filter { product.modulesBrought.contains($0.key) }.map(\.value)
      return product
    }
  }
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
  /// The entry of the package for the dependencies of the one judged, nil where that has it.
  let packageToAdd: String?
  let modules: [String]
  /// `modules`, and those that its targets need and its package holds in no product, so that no other entry names them.
  var modulesBrought: [String]
  /// Whether all it holds is.
  let isThereToBeImported: Bool

  var written: String { ".product(name: \"\(name)\", package: \"\(package)\")" }
}

/// Whether a target that needs a module both bring is told to depend on `one`: the package judged takes its package
/// itself, or it brings fewer modules along.
private func isTakenBefore(_ one: ProductTaken, _ other: ProductTaken) -> Bool {
  (one.packageToAdd == nil ? 0 : 1, one.modules.count, one.name)
    < (other.packageToAdd == nil ? 0 : 1, other.modules.count, other.name)
}

/// The entry of a package for the dependencies of the one in `folder`, as SwiftPM resolved it for the package `other`: at
/// `url`, in the folder `path`, which are one for a package that is taken by its folder.
func entry(
  ofPackageAt url: String, in path: String, version: String, takenBy other: String,
  from folder: String
) -> String {
  if url == path {
    let (from, to) = (folder.split(separator: "/"), path.split(separator: "/"))
    let shared = zip(from, to).prefix { $0 == $1 }.count
    let way = Array(repeating: "..", count: from.count - shared) + to.dropFirst(shared)
    return ".package(path: \"\(way.joined(separator: "/"))\")"
  }
  // it is said of a branch and of a revision too
  if version == "unspecified" {
    return
      ".package(url: \"\(url)\", …), with the requirement that the manifest of the package \(other) gives it,"
  }
  return ".package(url: \"\(url)\", from: \"\(version)\")"
}

/// A package as SwiftPM resolved it, and those it takes.
private struct PackageResolved: Decodable {
  let identity: String
  let url: String
  let version: String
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

  /// `other` is the package that takes this one, nil where the one judged, in `folder`, does so itself.
  func products(takenBy other: String?, from folder: String) throws -> [ProductTaken] {
    let package = try SwiftPackage.described(in: path, withEveryTrait: true)
    let modules = try package.modulesOfTargets(in: path)
    let ofAProduct = Set(package.products.flatMap(\.targets))
    return package.products.map { product in
      let targets = package.targets.filter { product.targets.contains($0.name) }
      let imported = targets.filter(\.isThereToBeImported)
      // a binary's module has a name no source holds, which is most often one of these
      let ofBinaries = targets.filter { $0.type == "binary" }
        .flatMap { [$0.c99name, moduleName(ofProduct: product.name)] }
      let held = imported.flatMap { modules[$0.name] ?? [] } + ofBinaries
      let ofNoProduct = package.targets(neededBy: product.targets).filter {
        $0.isThereToBeImported && !ofAProduct.contains($0.name)
      }
      return ProductTaken(
        name: product.name, package: identity,
        packageToAdd: other.map {
          entry(ofPackageAt: url, in: path, version: version, takenBy: $0, from: folder)
        },
        modules: held, modulesBrought: held + ofNoProduct.flatMap { modules[$0.name] ?? [] },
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
