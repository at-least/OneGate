import Foundation

/// A build of a Swift package that an entry makes in the package's folder, or takes as it finds it there.
private struct BuildOfAPackage {
  enum What: Equatable {
    /// `swift build --build-tests`, and what `swift test` builds first: the programs too.
    case tests
    /// `swift build`: every program and library.
    case everything
    /// One program or library, by its name; nil where the words name none.
    case product(String?)
  }

  /// From the repository's root, "" the root itself.
  let package: String
  let what: What
  /// Nil where a path taken does not say it.
  let configuration: String?
  /// Nil where a path taken does not say it either.
  let buildSystem: String?
  /// The build folder where the words name another than the package's `.build`.
  let folder: String?

  /// Whether what `taken` takes lies there once this one is made.
  func gives(_ taken: BuildOfAPackage) -> Bool {
    guard package == taken.package, folder == taken.folder,
      taken.configuration == nil || configuration == taken.configuration,
      taken.buildSystem == nil || buildSystem == taken.buildSystem
    else { return false }
    return switch (what, taken.what) {
    case (.tests, _), (.everything, .everything), (.everything, .product): true
    case (.product(let made), .product(let wanted)): made == wanted
    case (.everything, .tests), (.product, _): false
    }
  }
}

/// What the words of one `swift build`, `swift test` or `swift run` say of the build.
private struct SwiftWords {
  let subcommand: String
  private(set) var skipsTheBuild = false
  private(set) var buildsTests = false
  private(set) var options: [String: String] = [:]
  private(set) var names: [String] = []

  /// The options that stand before a value of their own, so that this is not taken for a program's name.
  private static let withAValue: Set = [
    "-c", "--configuration", "--package-path", "--scratch-path", "--build-path", "--build-system",
    "--product", "--target", "--filter", "--skip", "-j", "--jobs", "--num-workers", "--triple",
    "--sdk",
    "--swift-sdk", "--toolchain", "--traits", "--sanitize", "-Xswiftc", "-Xcc", "-Xlinker", "-Xcxx",
    "--cache-path", "--config-path", "--security-path", "--xunit-output", "--debugger",
    "--experimental-maximum-parallelization-width",
  ]

  /// Nil for the words of anything else.
  init?(_ words: [String]) {
    guard let first = words.first, ["build", "test", "run"].contains(first) else { return nil }
    subcommand = first
    var left = words.dropFirst()
    while let word = left.popFirst() {
      if word == "--skip-build" {
        skipsTheBuild = true
      } else if word == "--build-tests" {
        buildsTests = true
      } else if word.hasPrefix("--"), let sign = word.firstIndex(of: "=") {
        options[String(word[..<sign])] = String(word[word.index(after: sign)...])
      } else if Self.withAValue.contains(word) {
        options[word] = left.popFirst()
      } else if !word.hasPrefix("-") {
        names.append(word)
        // what follows is the program's own
        if first == "run" { break }
      }
    }
  }
}

extension DescriptionReader {
  /// Refuses an entry that takes the build of a package which no entry before it in its own part makes, while a check of
  /// another part makes it that may not have run on these files. Where each check and step of that part has `"reads"`, it
  /// is skipped on a branch where it passed before, and the build that then lies there is of whatever branch was built
  /// last: the entry would run on that one, and its pass be kept for files it never ran on. Where the part stands after the
  /// entry's, its build is made too late. A `"swift-test"` is held to a check of its own part already
  /// (`refuseTestsNoCheckBuilds`).
  mutating func refuseBuildsOfAnotherPart(in made: Description) {
    for (at, part) in made.parts.enumerated() {
      let entries = part.checks + part.steps
      for (index, entry) in entries.enumerated() {
        for taken in buildsTaken(by: entry) {
          let maker = GateSystem.allCases.filter {
            made.systems.contains($0) && runs(entry, of: part, on: $0)
          }.compactMap { system in
            self.maker(of: taken, for: at, upTo: entries[...index], on: system, in: made)
          }.first
          guard let maker else { continue }
          let words = maker.check.run.map { "\"\($0)\"" }.joined(separator: ", ")
          let folder =
            maker.check.folder.map { ", \"\(DescriptionKey.inFolder.rawValue)\": \"\($0)\"" } ?? ""
          let kind = index < part.checks.count ? "check" : "step"
          refuse(
            entry.line,
            "the \(kind) \(part.name)/\(entry.name) runs on a build that the check \(maker.part)/\(maker.check.name) makes, "
              + "\(maker.why): add to the part \(part.name), before it, a check with "
              + "\"\(DescriptionKey.run.rawValue)\": [\(words)]\(folder), or write this \(kind) in the part \(maker.part)"
          )
          break
        }
      }
    }
  }

  /// A check of a part that makes a build, and why that may not be of the files the entry is given that takes it.
  private struct Maker {
    let part: String
    let check: DescribedEntry
    let why: String
  }

  /// The check of another part than the one at `at` that makes `taken` on `system`, nil where something makes it of these
  /// files: one of `own`, which are the entry that takes it, whose line may build first, and those before it in its part;
  /// or a check of a part before that runs whole each time.
  private func maker(
    of taken: BuildOfAPackage, for at: Int, upTo own: ArraySlice<DescribedEntry>,
    on system: GateSystem, in made: Description
  ) -> Maker? {
    func makes(_ entry: DescribedEntry, of its: DescribedPart) -> Bool {
      runs(entry, of: its, on: system) && buildsMade(by: entry).contains { $0.gives(taken) }
    }
    if own.contains(where: { makes($0, of: made.parts[at]) }) { return nil }
    var found: Maker?
    for (its, other) in made.parts.enumerated() where its != at {
      guard let check = other.checks.first(where: { makes($0, of: other) }) else { continue }
      let isSkipped = (other.checks + other.steps).allSatisfy {
        $0.reads != nil || !runs($0, of: other, on: system)
      }
      if its < at, !isSkipped { return nil }
      let why =
        its > at
        ? "and that part stands after this one, so the build that lies there may be another branch's"
        : "and that part may be skipped, as each check and step of it has \"\(DescriptionKey.reads.rawValue)\", and the "
          + "build that lies there then be another branch's"
      found = found ?? Maker(part: other.name, check: check, why: why)
    }
    return found
  }

  private func runs(_ entry: DescribedEntry, of part: DescribedPart, on system: GateSystem) -> Bool
  {
    (entry.onlyOn ?? part.onlyOn).map { $0 == system } ?? true
  }

  /// A run that has to fail leaves none to rely on.
  private func buildsMade(by entry: DescribedEntry) -> [BuildOfAPackage] {
    if entry.mustFail { return [] }
    return swiftWords(of: entry).compactMap { words in
      if words.skipsTheBuild { return nil }
      return switch words.subcommand {
      case "test": build(words, .tests, in: entry.folder)
      case "run": build(words, .product(words.names.first), in: entry.folder)
      case _ where words.buildsTests: build(words, .tests, in: entry.folder)
      case _ where words.options["--product"] != nil:
        build(words, .product(words.options["--product"]), in: entry.folder)
      // the modules of a target alone, which no program runs on
      case _ where words.options["--target"] != nil: nil
      default: build(words, .everything, in: entry.folder)
      }
    }
  }

  /// By `--skip-build`, or by a path of a program in a package's build folder, among the words or the variables.
  private func buildsTaken(by entry: DescribedEntry) -> [BuildOfAPackage] {
    let swift = swiftWords(of: entry)
    let skipping = swift.filter(\.skipsTheBuild).compactMap { words in
      build(
        words, words.subcommand == "run" ? .product(words.names.first) : .tests, in: entry.folder)
    }
    // a build's own words may name its folder
    if !swift.isEmpty { return skipping }
    let values = entry.environment.sorted { $0.key < $1.key }.map(\.value)
    return [(entry.run + values, entry.folder), (entry.under, entry.startsIn)].flatMap {
      words, folder in
      words.flatMap { $0.split { $0.isWhitespace || ";&|()'\"`=:".contains($0) } }
        .compactMap { programBuilt(at: String($0), in: folder) }
    }
  }

  /// Each `swift` that the entry's words start, by itself or in a shell's line.
  private func swiftWords(of entry: DescribedEntry) -> [SwiftWords] {
    started(entry.run).flatMap { started -> [SwiftWords] in
      switch started {
      case .program("swift", let words, _): return [SwiftWords(words)].compactMap(\.self)
      case .program: return []
      case .command(let line):
        return line.split { $0.isNewline || ";&|()`".contains($0) }.compactMap { command in
          let words = command.split(separator: " ").map { $0.trimmingCharacters(in: ["'", "\""]) }
          guard let at = words.firstIndex(of: "swift") else { return nil }
          return SwiftWords(Array(words[(at + 1)...]))
        }
      }
    }
  }

  private func build(_ words: SwiftWords, _ what: BuildOfAPackage.What, in folder: String?)
    -> BuildOfAPackage?
  {
    let given = words.options
    guard
      let package = package(
        of: given["--package-path"].map { ["--package-path", $0] } ?? [], in: folder)
    else { return nil }
    return BuildOfAPackage(
      package: package, what: what,
      configuration: given["-c"] ?? given["--configuration"] ?? "debug",
      buildSystem: given["--build-system"] ?? "the default",
      folder: given["--scratch-path"] ?? given["--build-path"]
    )
  }

  /// The program at `server/.build/release/server`, or below the folder of a system there.
  private func programBuilt(at path: String, in folder: String?) -> BuildOfAPackage? {
    let names = path.split(separator: "/").map(String.init)
    guard let at = names.firstIndex(of: ".build"),
      let configuration = names[at...].first(where: { ["debug", "release"].contains($0) }),
      let program = names.last, program != configuration, !path.hasPrefix("/"),
      let package = fromTheRoot(names[..<at].joined(separator: "/"), in: folder),
      files.contains(package.isEmpty ? "Package.swift" : "\(package)/Package.swift")
    else { return nil }
    return BuildOfAPackage(
      package: package, what: .product(program), configuration: configuration, buildSystem: nil,
      folder: nil)
  }
}
