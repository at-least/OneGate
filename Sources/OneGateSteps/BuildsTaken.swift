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
  /// The build folder where the words name another than the package's `.build`, from the repository's root.
  let folder: String?

  /// Whether what `taken` takes lies there once this one is made, or may do: any build there counts for a program whose name
  /// the words do not tell.
  func mayGive(_ taken: BuildOfAPackage) -> Bool {
    guard package == taken.package, folder == taken.folder,
      taken.configuration == nil || configuration == taken.configuration,
      taken.buildSystem == nil || buildSystem == taken.buildSystem
    else { return false }
    return switch (what, taken.what) {
    case (.tests, _), (.everything, .everything), (_, .product(nil)), (.everything, .product): true
    case (.product(let made), .product(let wanted)): made == wanted
    case (.everything, .tests), (.product, _): false
    }
  }

  /// What makes it, run at the repository's root.
  var words: [String] {
    var words = ["swift", "build"]
    switch what {
    case .tests: words.append("--build-tests")
    case .everything, .product(nil): break
    case .product(let name?): words += ["--product", name]
    }
    if let configuration, configuration != Self.debug { words += ["-c", configuration] }
    if !package.isEmpty { words += ["--package-path", package] }
    if let buildSystem, buildSystem != Self.theDefault { words += ["--build-system", buildSystem] }
    if let folder { words += ["--scratch-path", folder] }
    return words
  }

  static let debug = "debug"
  static let theDefault = "the default"
}

private struct PartOfALine {
  let text: Substring
  /// The character that ends it, nil at the line's end.
  let end: Character?

  /// Whether what the next one prints stands in its place in the line.
  var opensASubstitution: Bool { end == "`" || end == "(" && text.hasSuffix("$") }
}

/// A parenthesis or a pair of backticks that is open in a shell's line, or the line itself.
private struct OpenInALine {
  /// The one that its commands start in, from the repository's root; nil where the line does not tell it.
  var folder: String?
  /// Those that `pushd` left, which `popd` goes back to, the last first.
  var leftByPushd: [String?] = []
  /// Whether what its commands print stands in its place in the line.
  let isPrinted: Bool
  /// Where among the commands found those are that print where a build lies.
  var showing: [Int] = []
}

/// A command that an entry's words start.
private struct CommandOfAnEntry {
  /// Nil where it is another program's, or does nothing with a build.
  let swift: SwiftWords?
  /// Its words but those that `swift` reads, which may name a build folder as they make it: a path among them is taken.
  let others: [String]
  /// The folder it starts in, from the repository's root, "" the root itself.
  let folder: String
  /// What the line takes of the build folder whose path it has the command print, by `$(swift build --show-bin-path)/kite`.
  var takesOfItsFolder: BuildOfAPackage.What?
}

/// What the words of one `swift build`, `swift test` or `swift run` say of the build.
private struct SwiftWords {
  let subcommand: String
  private(set) var skipsTheBuild = false
  /// It prints where the build lies, and builds nothing.
  private(set) var showsItsFolder = false
  private(set) var buildsTests = false
  private(set) var options: [String: String] = [:]
  private(set) var names: [String] = []
  /// What `swift run` gives its program.
  private(set) var ofItsProgram: [String] = []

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
      } else if word == "--show-bin-path" {
        showsItsFolder = true
      } else if word == "--build-tests" {
        buildsTests = true
      } else if word.hasPrefix("--"), let sign = word.firstIndex(of: "=") {
        options[String(word[..<sign])] = String(word[word.index(after: sign)...])
      } else if Self.withAValue.contains(word) {
        options[word] = left.popFirst()
      } else if !word.hasPrefix("-") {
        names.append(word)
        if first == "run" {
          ofItsProgram = Array(left)
          break
        }
      }
    }
  }
}

extension DescriptionReader {
  /// Refuses an entry that takes the build of a package from another that may be skipped where this one runs. A step is
  /// skipped by itself on a branch where it passed for what it `"reads"`, but where the entry `"needs"` it, and a part is
  /// skipped whole where each check and step of it has `"reads"`; the build that then lies there is of whatever branch was
  /// built last. The entry would run on that one, and its pass be kept for files it never ran on. One that stands after
  /// the entry, in its part or in another, makes its build too late. A `"swift-test"` is held to a check of its own part already
  /// (`refuseTestsNoCheckBuilds`).
  mutating func refuseBuildsOfAnotherBranch(in made: Description) {
    for (at, part) in made.parts.enumerated() {
      let entries = part.checks + part.steps
      for (index, entry) in entries.enumerated() {
        for taken in buildsTaken(by: entry) {
          let maker = GateSystem.allCases.filter {
            made.systems.contains($0) && runs(entry, of: part, on: $0)
          }.compactMap { system in
            self.maker(of: taken, for: index, of: at, on: system, in: made)
          }.first
          guard let maker else { continue }
          let its = maker.isAStep ? "step" : "check"
          let kind = index < part.checks.count ? "check" : "step"
          let fix =
            maker.part != part.name
            ? mend(of: maker, for: kind, in: part)
            : maker.isAfter
              ? standingBefore(maker, for: kind, in: part) : needing(maker, by: entry)
          refuse(
            entry.line,
            "the \(kind) \(part.name)/\(entry.name) runs on a build that the \(its) "
              + "\(maker.part)/\(maker.entry.name) makes, \(maker.why): \(fix)")
          break
        }
      }
    }
  }

  /// What a script builds no refusal here can know, so each says what to write where one does.
  private func needing(_ maker: Maker, by entry: DescribedEntry) -> String {
    let needs = "\"\(DescriptionKey.needs.rawValue)\""
    let name = "\"\(maker.entry.name)\""
    return
      (entry.needs.isEmpty ? "add \(needs): [\(name)]" : "add \(name) to its \(needs)")
      + ", by which it runs first; where a script of this part builds it too, which is not seen, write that as a check with "
      + check(making: maker)
  }

  private func aCheckOfItsOwn(making maker: Maker, in part: DescribedPart) -> String {
    "add to the part \(part.name), before it, a check with \(check(making: maker)), in place of a script there that builds it, "
      + "which is not seen"
  }

  /// For one of the entry's own part that makes the build after it; no step runs before a check.
  private func standingBefore(_ maker: Maker, for kind: String, in part: DescribedPart) -> String {
    let its = maker.isAStep ? "step" : "check"
    let needs = "\"\(DescriptionKey.needs.rawValue)\": [\"\(maker.entry.name)\"]"
    return aCheckOfItsOwn(making: maker, in: part)
      + (maker.isAStep && kind == "check"
        ? ""
        : ", or write the \(its) \(maker.entry.name) before it"
          + (maker.isAStep && maker.entry.reads != nil
            ? ", with \(needs) in this one, as that step may be skipped by itself" : ""))
  }

  private func mend(of maker: Maker, for kind: String, in part: DescribedPart) -> String {
    aCheckOfItsOwn(making: maker, in: part) + ", or write "
      + (maker.isAStep
        ? "it as a step of the part \(maker.part), with \"\(DescriptionKey.needs.rawValue)\": [\"\(maker.entry.name)\"]"
        : "this \(kind) in the part \(maker.part)")
  }

  /// The keys of a check that makes the build: the maker's own where they are a `swift build` alone.
  private func check(making maker: Maker) -> String {
    let started = started(maker.entry.run)
    let isABuildAlone =
      if started.count == 1, case .program("swift", let words, _)? = started.first {
        words.first == "build"
      } else { false }
    let words = isABuildAlone ? maker.entry.run : maker.build.words
    let folder = isABuildAlone ? maker.entry.folder : nil
    return
      "\"\(DescriptionKey.run.rawValue)\": [\(words.map { "\"\($0)\"" }.joined(separator: ", "))]"
      + (folder.map { ", \"\(DescriptionKey.inFolder.rawValue)\": \"\($0)\"" } ?? "")
  }

  /// What makes a build, and why that may not be of the files the entry is given that takes it.
  private struct Maker {
    let part: String
    let entry: DescribedEntry
    let build: BuildOfAPackage
    let isAStep: Bool
    /// Whether it runs once the entry that takes the build has ended.
    let isAfter: Bool
    let why: String
  }

  /// What makes `taken` on `system` for the entry at `index` of the part at `at`, nil where nothing does, or where one makes
  /// it of these files each time that entry runs: the entry itself, whose line may build first, a check before it in its
  /// part, a step before it that it needs, or one of its part or a part before that is not skipped. An `"only-in-all"`
  /// entry is no other: `one-gate test`, which skips what passed, runs it where it failed for the last commit's files.
  private func maker(
    of taken: BuildOfAPackage, for index: Int, of at: Int, on system: GateSystem,
    in description: Description
  ) -> Maker? {
    func made(by entry: DescribedEntry, of its: DescribedPart) -> BuildOfAPackage? {
      runs(entry, of: its, on: system) ? buildsMade(by: entry).first { $0.mayGive(taken) } : nil
    }
    let reads = "\"\(DescriptionKey.reads.rawValue)\""
    let anothers = "the build that lies there then be another branch's"
    let part = description.parts[at]
    let entry = (part.checks + part.steps)[index]
    var found: Maker?
    let checksBefore = part.checks[..<min(index, part.checks.count)]
    if ([entry] + checksBefore).contains(where: { made(by: $0, of: part) != nil }) { return nil }
    let needed = needs(of: entry, in: part)
    for step in part.steps.prefix(max(0, index - part.checks.count)) {
      guard let build = made(by: step, of: part) else { continue }
      if step.reads == nil || needed.contains(step.name) { return nil }
      found =
        found
        ?? Maker(
          part: part.name, entry: step, build: build, isAStep: true, isAfter: false,
          why: "and that step may be skipped by itself, as it has \(reads), and \(anothers)")
    }
    for (place, later) in (part.checks + part.steps).enumerated() where place > index {
      guard let build = made(by: later, of: part) else { continue }
      let isAStep = place >= part.checks.count
      found =
        found
        ?? Maker(
          part: part.name, entry: later, build: build, isAStep: isAStep, isAfter: true,
          why:
            "and that \(isAStep ? "step" : "check") stands after this one, so the build that lies there may be another branch's"
        )
    }
    for (its, other) in description.parts.enumerated() where its != at {
      let isSkipped = (other.checks + other.steps).allSatisfy {
        $0.reads != nil || !runs($0, of: other, on: system)
      }
      for (place, maker) in (other.checks + other.steps).enumerated() {
        guard let build = made(by: maker, of: other) else { continue }
        let isAStep = place >= other.checks.count
        let why: String
        if its > at {
          why =
            "and that part stands after this one, so the build that lies there may be another branch's"
        } else if !(isAStep ? maker.reads != nil : isSkipped) {
          return nil
        } else {
          why =
            isAStep
            ? "and that step may be skipped, as it has \(reads), and \(anothers)"
            : "and that part may be skipped, as each check and step of it has \(reads), and \(anothers)"
        }
        found =
          found
          ?? Maker(
            part: other.name, entry: maker, build: build, isAStep: isAStep, isAfter: its > at,
            why: why)
      }
    }
    return found
  }

  /// The steps that run before `entry` where it runs: those it needs, and those that these need. Only those that stand
  /// before it are looked at, as a description that says otherwise is read to its end too, and refused for that.
  private func needs(of entry: DescribedEntry, in part: DescribedPart) -> Set<String> {
    let before = part.steps.prefix { $0.name != entry.name }
    return before.filter { entry.needs.contains($0.name) }.reduce(into: Set(entry.needs)) {
      $0.formUnion(needs(of: $1, in: part))
    }
  }

  private func runs(_ entry: DescribedEntry, of part: DescribedPart, on system: GateSystem) -> Bool
  {
    (entry.onlyOn ?? part.onlyOn).map { $0 == system } ?? true
  }

  /// A run that has to fail leaves none to rely on.
  private func buildsMade(by entry: DescribedEntry) -> [BuildOfAPackage] {
    if entry.mustFail { return [] }
    return commands(of: entry).compactMap { command in
      guard let words = command.swift, !words.skipsTheBuild, !words.showsItsFolder else {
        return nil
      }
      return switch words.subcommand {
      case "test": build(words, .tests, in: command.folder)
      case "run": build(words, .product(words.names.first), in: command.folder)
      case _ where words.buildsTests: build(words, .tests, in: command.folder)
      case _ where words.options["--product"] != nil:
        build(words, .product(words.options["--product"]), in: command.folder)
      // the modules of a target alone, which no program runs on
      case _ where words.options["--target"] != nil: nil
      default: build(words, .everything, in: command.folder)
      }
    }
  }

  /// By `--skip-build`, by the folder that `--show-bin-path` prints, or by a path of a program in a package's build folder,
  /// among the words or the variables.
  private func buildsTaken(by entry: DescribedEntry) -> [BuildOfAPackage] {
    func programsBuilt(named words: [String], in folder: String?) -> [BuildOfAPackage] {
      words.flatMap { $0.split { $0.isWhitespace || ";&|()'\"`=:".contains($0) } }
        .compactMap { programBuilt(at: String($0), in: folder) }
    }
    let taken = commands(of: entry).flatMap { command in
      let whole: BuildOfAPackage? = command.swift.flatMap { words in
        let what =
          words.skipsTheBuild
          ? words.subcommand == "run" ? .product(words.names.first) : .tests
          : command.takesOfItsFolder
        return what.flatMap { build(words, $0, in: command.folder) }
      }
      return [whole].compactMap(\.self) + programsBuilt(named: command.others, in: command.folder)
    }
    let values = entry.environment.sorted { $0.key < $1.key }.map(\.value)
    return taken + programsBuilt(named: values, in: entry.startsIn)
  }

  /// Each command that the entry's words start, and that those of the program do which it runs under.
  private func commands(of entry: DescribedEntry) -> [CommandOfAnEntry] {
    commands(of: entry.under, before: entry.run, in: entry.startsIn ?? "")
  }

  /// Those of `words`, and of the words `behind` them, which the last program of `words` starts where it is not known to
  /// start another.
  private func commands(of words: [String], before behind: [String] = [], in folder: String)
    -> [CommandOfAnEntry]
  {
    let start = started(words).first
    if case .command(let line)? = start {
      let at = words.firstIndex(of: line)
      guard let there = placeThatEnvGoesTo(by: words[..<(at ?? words.count)], from: folder) else {
        return []
      }
      let given = at.map { Array(words[($0 + 1)...]) } ?? []
      let startsThem = Self.startsWhatItIsGiven(line[...])
      let others = at.map { words[..<$0] + (startsThem ? [] : given) } ?? words[...]
      return [CommandOfAnEntry(swift: nil, others: Array(others), folder: there)]
        + commands(ofALine: line, given: given + behind, in: there)
        + (startsThem ? [] : commands(of: behind, orNone: there))
    }
    var before = words
    var swift: SwiftWords?
    if case .program("swift", let its, _)? = start {
      swift = SwiftWords(its)
      if swift != nil { before = before.dropLast(its.count + 1) }
    }
    guard let there = placeThatEnvGoesTo(by: before[...], from: folder) else { return [] }
    let others = before + (swift?.ofItsProgram ?? [])
    return [CommandOfAnEntry(swift: swift, others: others, folder: there)]
      + commands(of: behind, orNone: there)
  }

  private func commands(of behind: [String], orNone folder: String) -> [CommandOfAnEntry] {
    behind.isEmpty ? [] : commands(of: behind, in: folder)
  }

  /// Whether a shell's words start what the shell was given behind its line.
  private static func startsWhatItIsGiven(_ text: Substring) -> Bool {
    ["$@", "${@}", "$*", "${*}"].contains { text.contains($0) }
  }

  /// Where `env -C server` and `env --chdir=server` start the program that stands behind them in `words`: `folder` where
  /// none of these does, nil where one goes to a place that is not known.
  private func placeThatEnvGoesTo(by words: ArraySlice<String>, from folder: String) -> String? {
    var here = folder
    var left = words
    var isOfEnv = false
    while let word = left.popFirst() {
      if (word as NSString).lastPathComponent == "env" {
        isOfEnv = true
        continue
      }
      guard isOfEnv else { continue }
      let named: String?
      switch word {
      case "-C", "--chdir": named = left.popFirst()
      case _ where word.hasPrefix("--chdir="): named = String(word.dropFirst("--chdir=".count))
      case _ where word.hasPrefix("-C"): named = String(word.dropFirst(2))
      case "-u", "--unset", "-P":
        left = left.dropFirst()
        continue
      default:
        isOfEnv = word.hasPrefix("-") || word.contains("=")
        continue
      }
      guard let there = named.flatMap({ placeNamed($0, from: here) }) else { return nil }
      here = there
    }
    return here
  }

  /// Nil where only the shell knows it (`"$1"`, `~`, `-`), or it is outside the repository.
  private func placeNamed(_ word: String, from folder: String) -> String? {
    word.isEmpty || word.contains(/^[~+-]|\$/) ? nil : fromTheRoot(word, in: folder)
  }

  /// The commands of a shell's line, each in the folder that the `cd`, `pushd` or `popd` before it goes to, within its
  /// parentheses, or its own `env -C`. Those in a place that is not known (`cd "$1"`) are left out. `given` stands behind the
  /// line: `$0`, and what `"$@"` starts where it stands in the line.
  private func commands(ofALine line: String, given behind: [String], in folder: String)
    -> [CommandOfAnEntry]
  {
    var found: [CommandOfAnEntry] = []
    var open = [OpenInALine(folder: folder, isPrinted: false)]
    var isInBackticks = false
    let parts = partsOfALine(line)
    for (index, part) in parts.enumerated() {
      var words = Self.words(in: part.text)
      let given = Self.withoutRedirections(words.dropFirst()).filter { $0 != "--" }
      let its = open[open.count - 1].folder
      switch words.first {
      case nil: break
      case "cd", "pushd":
        if words.first == "pushd" {
          // alone or with a number it turns those it left round, which is not followed
          let isAFolder = given.count == 1 && !given[0].hasPrefix("+") && !given[0].hasPrefix("-")
          open[open.count - 1].leftByPushd =
            isAFolder ? open[open.count - 1].leftByPushd + [its] : []
        }
        open[open.count - 1].folder =
          given.count == 1 ? its.flatMap { placeNamed(given[0], from: $0) } : nil
      case "popd":
        let last = open[open.count - 1].leftByPushd.popLast() ?? nil
        open[open.count - 1].folder = given.isEmpty ? last : nil
      default:
        // those of `swift "$@"` are swift's, and else what is given starts a program of its own
        if let at = words.firstIndex(where: { Self.startsWhatItIsGiven($0[...]) }) {
          let hasItsName = at > 0 && ["$0", "${0}"].contains(words[at - 1])
          let own = words[..<(hasItsName ? at - 1 : at)]
          let handed = hasItsName ? behind : Array(behind.dropFirst())
          if own.last == "swift", SwiftWords(handed) != nil {
            words = own + handed
          } else {
            if let its, let here = placeThatEnvGoesTo(by: own, from: its) {
              found += commands(of: handed, orNone: here)
            }
            words = Array(own)
          }
        }
        // a folder that `env -C swift` goes to may have the program's name
        let at = words.indices.first {
          words[$0] == "swift" && SwiftWords(Array(words[($0 + 1)...])) != nil
        }
        if let its, let here = placeThatEnvGoesTo(by: words[..<(at ?? words.count)], from: its) {
          let swift = at.flatMap { SwiftWords(Array(words[($0 + 1)...])) }
          let others =
            if let at, let swift { Array(words[..<at]) + swift.ofItsProgram } else { words }
          if swift?.showsItsFolder == true { open[open.count - 1].showing.append(found.count) }
          found.append(CommandOfAnEntry(swift: swift, others: others, folder: here))
        }
      }
      let opens = part.end == "(" || part.end == "`" && !isInBackticks
      if part.end == "`" { isInBackticks.toggle() }
      if opens {
        open.append(
          OpenInALine(
            folder: open[open.count - 1].folder, leftByPushd: open[open.count - 1].leftByPushd,
            isPrinted: part.opensASubstitution))
      } else if part.end == ")" || part.end == "`", open.count > 1 {
        let closed = open.removeLast()
        if closed.isPrinted {
          // what stands right behind it is a path in that folder
          let program = Self.program(behind: parts[index + 1].text)
          for at in closed.showing { found[at].takesOfItsFolder = .product(program) }
        } else {
          open[open.count - 1].showing += closed.showing
        }
      }
    }
    return found
  }

  /// `judge` of the `/judge --all` that stands behind the folder of a build, whose quote may end first (`"$(…)"/judge`); nil
  /// where no name stands there, or one that only the shell knows.
  private static func program(behind text: Substring) -> String? {
    let path = text.prefix { !$0.isWhitespace }.filter { !"\"'".contains($0) }
    guard path.hasPrefix("/"), !path.contains("$"), let name = path.split(separator: "/").last
    else { return nil }
    return String(name)
  }

  /// The words of one command of a shell's line, without its quotes and what stands before a command there.
  private static func words(in command: Substring) -> [String] {
    Array(
      command.split(whereSeparator: \.isWhitespace)
        .map { $0.trimmingCharacters(in: ["'", "\""]) }
        .drop { ["!", "{", "if", "then", "else", "do", "while", "until"].contains($0) })
  }

  /// The words but `>/dev/null`, `2> log` and their like.
  private static func withoutRedirections(_ words: ArraySlice<String>) -> [String] {
    var kept: [String] = []
    var left = words
    while let word = left.popFirst() {
      if !word.contains(where: { "<>".contains($0) }) {
        kept.append(word)
      } else if word.hasSuffix(">") || word.hasSuffix("<") {
        left = left.dropFirst()
      }
    }
    return kept
  }

  /// A shell's line cut at what ends a command, one that a `\` continues being one. A quoted one is not told from another.
  private func partsOfALine(_ line: String) -> [PartOfALine] {
    var parts: [PartOfALine] = []
    var rest = line.replacing("\\\n", with: "")[...]
    while let at = rest.firstIndex(where: { $0.isNewline || ";&|()`".contains($0) }) {
      parts.append(PartOfALine(text: rest[..<at], end: rest[at]))
      rest = rest[rest.index(after: at)...]
    }
    return parts + [PartOfALine(text: rest, end: nil)]
  }

  private func build(_ words: SwiftWords, _ what: BuildOfAPackage.What, in folder: String)
    -> BuildOfAPackage?
  {
    let given = words.options
    let named = given["--package-path"]
    // a variable, whose folder only the shell knows
    if named?.contains("$") == true { return nil }
    guard let package = package(of: named.map { ["--package-path", $0] } ?? [], in: folder) else {
      return nil
    }
    let scratch = (given["--scratch-path"] ?? given["--build-path"]).map {
      fromTheRoot($0, in: folder) ?? $0
    }
    return BuildOfAPackage(
      package: package, what: what,
      configuration: given["-c"] ?? given["--configuration"] ?? BuildOfAPackage.debug,
      buildSystem: given["--build-system"] ?? BuildOfAPackage.theDefault,
      folder: scratch == fromTheRoot(".build", in: package) ? nil : scratch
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
