import Foundation
import SwiftParser
import SwiftSyntax
import Synchronization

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
    var isThereToBeImported: Bool { ["library", "system-target"].contains(type) }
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

  /// The package in `folder`, of which nothing is resolved or fetched, and in which nothing is written.
  static func described(in folder: String) throws -> SwiftPackage {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try inFolder { scratch in
      let words = [
        "swift", "package", "--scratch-path", scratch, "describe", "--type", "json",
      ]
      return try decoder.decode(SwiftPackage.self, from: Data(try answer(words, in: folder).utf8))
    }
  }
}

/// Refuses a target of the packages of `manifests` that imports what it does not depend on, or depends on what none of
/// its files imports. SwiftPM says nothing of either.
func refuseDependenciesOffTheImports(_ manifests: [String], repository: String) throws {
  let off = try manifests.flatMap { manifest in
    let folder = (manifest as NSString).deletingLastPathComponent
    return try dependenciesOffTheImports(package: "\(repository)/\(folder)").map {
      "\(manifest): \($0)"
    }
  }
  if !off.isEmpty {
    throw Refused(
      "\(off.joined(separator: "\n"))\na target's dependencies are what its files import, no more and no less. SwiftPM "
        + "orders a build by them alone: an import they do not name is found where something else had its module built in "
        + "time, and is no such module where nothing had. Where no file of a target imports what it needs (code a plugin "
        + "writes does), one of its files imports it too")
  }
}

/// Each import of the package in `folder` that its target does not depend on, and each dependency no file of its target
/// imports, with the mend of each, by the targets' names.
func dependenciesOffTheImports(package folder: String) throws -> [String] {
  let package = try SwiftPackage.described(in: folder)
  let own = package.targets.filter { $0.type != "test" }
  let productsNamed = Set(package.targets.flatMap { $0.productDependencies ?? [] })
  let swiftTargets = package.targets.filter { $0.moduleType == "SwiftTarget" }
    .sorted { $0.name < $1.name }
  let importsOfEach = try importsOfTargets(swiftTargets, in: folder)
  // asked once, and only where a product is not imported by its own name
  var modules: [String: [String]?]?
  return try zip(swiftTargets, importsOfEach).flatMap { target, imports -> [String] in
    let targets = target.targetDependencies ?? []
    let products = target.productDependencies ?? []

    let named = Set(
      own.filter { targets.contains($0.name) }.map(\.c99name) + products.map(moduleName)
        + [target.c99name])
    let notNamed = imports.keys.filter { !named.contains($0) }.sorted().compactMap {
      module -> String? in
      let mend: String
      if let found = own.first(where: { $0.c99name == module }) {
        mend = "add \"\(found.name)\" to its dependencies"
      } else if let product = productsNamed.first(where: { moduleName(ofProduct: $0) == module }),
        let other = package.targets.first(where: {
          $0.productDependencies?.contains(product) == true
        })
      {
        mend = "add the product \(product) to its dependencies, as target \(other.name) has it"
      } else {
        return nil
      }
      return "target \(target.name) imports \(module) (\(imports[module] ?? "")) and does not "
        + "depend on it: \(mend)"
    }

    let targetsForNothing = own.filter {
      targets.contains($0.name) && $0.isThereToBeImported && imports[$0.c99name] == nil
    }
    .map(\.name)
    let productsForNothing = try products.filter { product in
      if imports[moduleName(ofProduct: product)] != nil { return false }
      let known = try modules ?? modulesOfProducts(ofPackage: folder)
      modules = known
      // nil where the product holds what is not there to be imported
      guard let held = known[product] ?? nil else { return false }
      return !held.contains { imports[$0] != nil }
    }
    return notNamed
      + (targetsForNothing + productsForNothing).sorted().map {
        "target \(target.name) depends on \($0), which none of its files imports: delete it from its dependencies"
      }
  }
}

/// The modules of each product of the packages that the one in `folder` takes, by the product's name, and nil for a
/// product with a target that is not there to be imported. SwiftPM resolves the packages for it, as a build does.
private func modulesOfProducts(ofPackage folder: String) throws -> [String: [String]?] {
  struct Resolved: Decodable {
    let path: String
    let dependencies: [Resolved]
  }
  let resolved = try JSONDecoder().decode(
    Resolved.self,
    from: Data(
      try answer(["swift", "package", "show-dependencies", "--format", "json"], in: folder).utf8))
  var modules: [String: [String]?] = [:]
  for taken in resolved.dependencies {
    let package = try SwiftPackage.described(in: taken.path)
    for product in package.products {
      let targets = package.targets.filter { product.targets.contains($0.name) }
      modules.updateValue(
        targets.allSatisfy(\.isThereToBeImported) ? targets.map(\.c99name) : nil,
        forKey: product.name)
    }
  }
  return modules
}

/// The name a product's module is imported by where it is the product's own, as most are: what no identifier holds is
/// an underscore there.
private func moduleName(ofProduct product: String) -> String {
  String(product.map { $0.isLetter || $0.isNumber ? $0 : "_" })
}

/// For each of `targets`, the first place each module is imported at, as `file:line`, in its Swift files: in every clause
/// of an `#if`, whichever is built.
private func importsOfTargets(
  _ targets: [SwiftPackage.Target], in folder: String
) throws -> [[String: String]] {
  let files = targets.enumerated().flatMap { index, target in
    target.sources.filter { $0.hasSuffix(".swift") }.sorted().map {
      (target: index, path: "\(target.path)/\($0)")
    }
  }
  let read = Mutex<[Int: [(module: String, line: Int)]]>([:])
  let notGiven = Mutex<NotRead?>(nil)
  DispatchQueue.concurrentPerform(iterations: files.count) { index in
    do throws(NotRead) {
      // one that is no text in UTF-8 is refused with the rules on Swift's syntax
      let text = try textInUTF8(ofFile: "\(folder)/\(files[index].path)") ?? ""
      let tree = Parser.parse(source: text)
      let imports = Imports(tree: tree)
      imports.walk(tree)
      read.withLock { $0[index] = imports.found }
    } catch {
      notGiven.withLock { $0 = error }
    }
  }
  if let error = notGiven.withLock({ $0 }) { throw error }
  var places = targets.map { _ in [String: String]() }
  for (index, found) in read.withLock({ $0 }).sorted(by: { $0.key < $1.key }) {
    let file = files[index]
    for each in found where places[file.target][each.module] == nil {
      places[file.target][each.module] = "\(file.path):\(each.line)"
    }
  }
  return places
}

private final class Imports: SyntaxVisitor {
  private(set) var found: [(module: String, line: Int)] = []
  private let converter: SourceLocationConverter

  init(tree: SourceFileSyntax) {
    converter = SourceLocationConverter(fileName: "", tree: tree)
    super.init(viewMode: .sourceAccurate)
  }

  override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
    if let module = node.path.first {
      found.append(
        (module.name.text, converter.location(for: node.positionAfterSkippingLeadingTrivia).line))
    }
    return .skipChildren
  }
}
