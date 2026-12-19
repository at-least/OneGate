import Foundation

/// The folder of a repository's gate, from its root, where `gate`, the command, finds the package.
package let gateFolder = "Gate"

/// The program the `gate` launcher builds from the gate's package and runs from the repository's root, which the
/// background looks for to see a gate at work.
package let gateProgram = "\(gateFolder)/.build/debug/gate"

/// The gate's `test`. `words` is the usage of the words it takes after `--all` (`["<mac host>"]`,
/// `["[server|android]…"]`), none when it takes none. `parts` makes the parts from them, refusing what it does not
/// take; it runs before the gate's own tests and the run, so what holds the machine for the run (a lock, a probe of
/// another machine) goes there too.
public struct TestCommand: ~Sendable {
  let words: [String]
  let parts: ([String]) throws -> [Part]

  public init(words: [String] = [], parts: @escaping ([String]) throws -> [Part]) {
    self.words = words
    self.parts = parts
  }
}

/// The flags given to a command, read by name: a name the command does not declare stops the gate there, as a
/// misspelled one would read as never given.
public struct Flags: Sendable {
  let given: Set<String>
  let declared: [String]

  public subscript(_ flag: String) -> Bool {
    precondition(
      declared.contains(flag),
      "the command reads the flag \(flag), which it does not declare: add it to the command's flags, or read one of "
        + "\(declared)")
    return given.contains(flag)
  }
}

/// A command of the gate beside `test`: its words, each given once, in order, none empty and none starting with `--`
/// (`["<filter>"]`), and the flags it may take after them (`["--in-debian"]`).
public struct Command: ~Sendable {
  let name: String
  let words: [String]
  let flags: [String]
  let work: (_ words: [String], _ flags: Flags) throws -> Void

  public init(
    _ name: String, words: [String] = [], flags: [String] = [],
    _ work: @escaping (_ words: [String], _ flags: Flags) throws -> Void
  ) {
    self.name = name
    self.words = words
    self.flags = flags
    self.work = work
  }
}

/// The gate's program, run by `gate <command> <words>` from the repository's root: `test [--all]`, after the gate's
/// own tests, or one of `commands`. Any other word is refused with every command's usage. `on` is every system the
/// gate's test runs on: a commit passed once each of them has a pass of it (`gate passed`), and no other runs it.
/// `frozen` is each file that may never change, by its path from the root, and the SHA-256 it must keep: a migration
/// that ran in production, whose database refuses it changed. The standard asks nothing else of it.
/// `simulatorKeepers` is for the one repository that keeps a Mac's own simulators (deletes those long unused, shuts one
/// down that a person's run left on): the files that do it, by their paths from the root. A project's tests take
/// OneGate's.
public func gateMain(
  on systems: [GateSystem], frozen: [String: String] = [:], simulatorKeepers: [String] = [],
  test: TestCommand,
  commands: [Command] = []
) -> Never {
  exit(
    gateRun(
      Array(CommandLine.arguments.dropFirst()), on: systems, frozen: frozen,
      simulatorKeepers: simulatorKeepers, test: test,
      commands: commands))
}

/// `repository` is the root, `.` as `gate` starts the program there.
func gateRun(
  _ arguments: [String], on systems: [GateSystem], frozen: [String: String] = [:],
  simulatorKeepers: [String] = [], test: TestCommand, commands: [Command],
  repository: String = ".", inAContainer: Bool = isInTheContainer,
  say: @escaping (Line) -> Void = say,
  privateRepositories: @escaping () throws -> [String] = privateRepositoriesGitHubGives
) -> Int32 {
  saidWhenSignalled(say: say) {
    gateAnswer(
      arguments, on: systems, frozen: frozen, simulatorKeepers: simulatorKeepers, test: test,
      commands: commands, repository: repository, inAContainer: inAContainer,
      privateRepositories: privateRepositories, say: say)
  }
}

private func gateAnswer(
  _ arguments: [String], on systems: [GateSystem], frozen: [String: String],
  simulatorKeepers: [String], test: TestCommand, commands: [Command], repository: String,
  inAContainer: Bool, privateRepositories: @escaping () throws -> [String],
  say: @escaping (Line) -> Void
) -> Int32 {
  do {
    if let refusal = commandRefusal(commands) { throw Refused(refusal) }
    if systems.isEmpty {
      throw Refused("gateMain(on:) names no system: name each the gate's test runs on, as .linux")
    }
    let usage = usage(test, commands)
    guard let name = arguments.first else { throw Refused(usage) }
    let rest = Array(arguments.dropFirst())
    // a program's own words come after --, and Gradle's after the folder
    let ownWords =
      name == "simulator"
      ? Array(rest.prefix { $0 != "--" }) : name == "gradle" ? Array(rest.prefix(1)) : rest
    if ownWords.contains("") {
      throw Refused("gate \(name) takes no empty word: \(usage)")
    }
    if name == "test" {
      let systemsSaid = TheGate.named(systems)
      guard systems.contains(.current) else {
        throw Refused(
          "the gate runs on \(systemsSaid) alone, as \(TheGate.said(.systems)) says, and this is "
            + "\(GateSystem.current.rawValue): run gate test there")
      }
      let (asked, words) = try Run.askedWithWords(by: rest, gate: TheGate.place)
      if test.words.isEmpty, let word = words.first {
        throw Refused("gate test takes no \(word): \(usage)")
      }
      // a word the test may do without picks among its parts, and a note is of them all
      let needed = test.words.filter { $0.hasPrefix("<") }.count
      if asked.notes, words.count > needed {
        throw Refused(
          "gate test --all --note tells of a pass of every part, so it takes no \(words.last ?? "")"
        )
      }
      if asked.givesWay { giveWayToOtherRuns() }
      try during("the wait for memory") { try waitForMemory(say: say) }
      let parts: [Part]
      do {
        parts = try test.parts(words)
      } catch let refused as Refused {
        throw Refused("\(refused): \(usage)")
      }
      if let part = parts.first(where: { part in part.system.map(systems.contains) == false }) {
        throw Refused(
          "the part \(part.name) is left to \(part.system?.rawValue ?? ""), where the gate does not say that it runs: "
            + "add that system to \(TheGate.said(.systems)), which names \(systemsSaid)")
      }
      if case .traced = asked.run {
        say(
          .passed(
            "gate: neither the standard nor the gate's own tests are checked, as this run is for the steps' reads alone"
          ))
        try linkReadsTheWorktreeLacks(repository: repository, say: say)
        return runGate(parts, repository: repository, run: asked.run, say: say)
      }
      func checked() throws -> Int32 {
        // before the standard, which would have the workflow mended first
        try during("the look at a private repository's workflow") {
          try refuseAWorkflowOfAPrivateRepository(
            repository: repository, say: say, privateRepositories: privateRepositories)
        }
        try during("the check of the standard") {
          try refuseWhatIsNotTheStandardOnce(
            repository: repository, systems: systems, frozen: frozen,
            simulatorKeepers: simulatorKeepers, say: say)
        }
        if !TheGate.fromTheDescription {
          try during("the gate's own tests") {
            try refuseGateTestsThatFail(repository: repository, say: say)
          }
        }
        // of the commits and the list GitHub gives, which no record of the tree holds, so on each run
        try during("the look for private repositories' names") {
          try refuseNamesOfPrivateRepositories(
            repository: repository, say: say, privateRepositories: privateRepositories)
        }
        try during("the look at the commits' trailers") {
          try refuseMessagesWithoutTheirTrailers(repository: repository, say: say)
        }
        if inAContainer {
          say(
            .passed(
              "gate: the plans' reviews were looked for by the gate that started this container"))
        } else {
          try plansLookedAt()
        }
        try linkReadsTheWorktreeLacks(repository: repository, say: say)
        return runGate(parts, repository: repository, run: asked.run, say: say)
      }
      // origin's review notes are fetched with the machine's keys, which no container is given
      func plansLookedAt() throws {
        try during("the look for the plans' reviews") {
          try refuseWorkOnPlansNotReviewed(repository: repository, say: say)
        }
      }
      guard asked.run == .all else { return try checked() }
      let holding = try Repository(holding: repository)
      let status: Int32
      let on: String
      let times: RunTimes?
      if GateSystem.current == .linux, !inAContainer {
        try plansLookedAt()
        (status, on, times) = try runInAContainer(
          words, repository: holding, names: parts.map(\.name), say: say)
      } else {
        let timer = RunTimer()
        let commit = try holding.commitOfTheFiles()
        status = try RunTimer.$current.withValue(timer) { try checked() }
        on = try toolchain()
        // of no commit when a file changed meanwhile, as the pass then is of none
        let held = isInterrupted ? nil : try holding.commitOfTheFiles()
        times =
          isInterrupted
          ? nil : timer.times(commit: commit == held ? commit : nil, on: on, passed: status == 0)
      }
      if let interruptedStatus { return interruptedStatus }
      if let times { try times.keep(in: holding) }
      guard asked.notes else { return status }
      if let times { try noteTimes(times, in: holding, say: say) }
      return status == 0 ? try noted(parts, on: on, for: systems, in: holding, say: say) : status
    }
    if name == "passed" {
      guard rest.count <= 1 else {
        throw Refused("gate passed takes one commit, HEAD when none is given: \(usage)")
      }
      try refuseUnlessPassed(
        rest.first ?? "HEAD", on: systems, in: try Repository(holding: repository), say: say)
      return 0
    }
    if name == "reads" {
      guard systems.contains(.linux) else {
        throw Refused(
          "gate reads runs the steps under strace on Linux, and \(TheGate.said(.systems)) names \(TheGate.named(systems)) alone"
        )
      }
      if let flag = rest.first(where: { $0.hasPrefix("--") && $0 != "--give-way" }) {
        throw Refused("gate reads takes no \(flag): \(usage)")
      }
      return try refuseReadsThatMissAFile(
        words: rest,
        program: TheGate.fromTheDescription
          ? try ownProgram() : try answer(["readlink", "-f", CommandLine.arguments[0]]),
        repository: repository, say: say)
    }
    if name == "shipped" {
      guard rest.count == 1, let target = rest.first else {
        throw Refused("gate shipped takes the folder to copy the shipped files into: \(usage)")
      }
      guard target.hasPrefix("/") else {
        throw Refused(
          "gate shipped takes the folder as an absolute path, as the gate runs from the repository's root: "
            + "gate shipped \"$PWD/\(target)\"")
      }
      try giveShipped(into: target, repository: repository, say: say)
      return 0
    }
    if name == "times" {
      if let word = rest.first { throw Refused("gate times takes no \(word): \(usage)") }
      try sayTimes(on: systems, in: try Repository(holding: repository), say: say)
      return 0
    }
    if name == "systems" {
      if let word = rest.first { throw Refused("gate systems takes no \(word): \(usage)") }
      say(.passed(systems.map(\.rawValue).joined(separator: " ")))
      return 0
    }
    if name == "standard" {
      if let word = rest.first { throw Refused("gate standard takes no \(word): \(usage)") }
      try during("the check of the standard") {
        try refuseWhatIsNotTheStandardOnce(
          repository: repository, systems: systems, frozen: frozen,
          simulatorKeepers: simulatorKeepers, say: say)
      }
      return 0
    }
    if name == "format" {
      if let word = rest.first { throw Refused("gate format takes no \(word): \(usage)") }
      let changed = try rewriteToTheStandard(repository: repository, frozen: Set(frozen.keys))
      say(
        .passed(
          changed.isEmpty
            ? "gate: every file was laid out as the standard has it already, so none changed"
            : "gate: laid out as the standard has them: \(changed.joined(separator: " "))"))
      return 0
    }
    if name == "gradle" {
      return try gradleByHand(rest, repository: repository, usage: usage)
    }
    if name == "simulator" {
      // to the errors, as the program's output is the command's
      return try runOnASimulator(rest) { line in
        switch line {
        case .passed(let text), .failed(let text): say(.failed(text))
        }
      }
    }
    guard let command = commands.first(where: { $0.name == name }) else {
      if TheGate.fromTheDescription {
        throw Refused("onegate \(oneGateVersion) has no command \(name): \(usage)")
      }
      throw Refused(
        "the gate has no command \(name) with the OneGate it pins, \(oneGateVersion); one a later OneGate has needs that "
          + "version in Gate/Package.swift: \(usage)")
    }
    let words = rest.prefix { !$0.hasPrefix("--") }
    let flags = rest.dropFirst(words.count)
    guard words.count == command.words.count, flags.allSatisfy(command.flags.contains),
      Set(flags).count == flags.count
    else {
      throw Refused("gate \(name) takes \(shape(command)): \(usage)")
    }
    try during("the command \(name)") {
      try command.work(Array(words), Flags(given: Set(flags), declared: command.flags))
    }
    return 0
  } catch {
    if let status = interruptedStatus { return status }
    say(.failed("gate: \(error)"))
    if arguments.first == "test", let flag = arguments.first(where: { $0.hasPrefix(Run.stepsTo) }) {
      TracedEnd.write(refusal: error, beside: String(flag.dropFirst(Run.stepsTo.count)), say: say)
    }
    return error is NotJudged ? notJudged : 1
  }
}

/// The exit status of a run that passed, once its pass is told of on origin.
private func noted(
  _ parts: [Part], on toolchain: String, for systems: [GateSystem], in repository: Repository,
  say: (Line) -> Void
) throws -> Int32 {
  do {
    try notePass(
      of: parts.map(\.name), on: toolchain, for: systems, in: repository, say: say)
    tellOfTheRecord("the commit's pass, noted on origin")
    return 0
  } catch let error as NotNoted {
    say(.failed("gate: \(error)"))
    return passedWithNoNote
  }
}

/// The standard is met by the whole tree, so its pass is recorded for the tree, as the gate's own tests' for Gate/'s:
/// a run on a tree that met it checks nothing again.
private func refuseWhatIsNotTheStandardOnce(
  repository folder: String, systems: [GateSystem], frozen: [String: String],
  simulatorKeepers: [String], say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let repository = try Repository(holding: folder)
  let entry = standardEntry(on: try toolchain())
  let (tree, untrusted) = try repository.writeTree()
  if untrusted == nil, try recordHolds(try repository.recordFile(of: tree), entry: entry) {
    say(.passed("gate: the files met the standard as they are, so it was not checked again"))
    return
  }
  try refuseWhatIsNotTheStandard(
    repository: folder, systems: systems, frozen: frozen, simulatorKeepers: simulatorKeepers)
  say(.passed("gate: the files meet the standard (\(seconds(since: began))s)"))
  RunTimer.current?.step("\(ofTheGateItself)standard", since: began, passed: true)
  #if !os(macOS)
    if !(try xcodeSpecs(repository: folder, frozen: Set(frozen.keys))).isEmpty {
      say(
        .passed(
          "gate: the Xcode projects' settings are left to a gate test on macOS, where Xcode is"))
    }
  #endif
  guard untrusted == nil, try repository.writeTree().id == tree else { return }
  try add(entry, toRecord: try repository.recordFile(of: tree))
  tellOfTheRecord("the standard", isOfTheGateItself: true)
}

/// The build system of a gate's package, for `gate`'s build and the gate's tests alike, which then share one build:
/// the native one does nothing in a second when nothing changed, where the default takes five (measured 2026-12-15).
/// With Swift 6.4.3 on Linux, of a gate of 22 files, a build that found nothing to do took 0.9 s for `gate` and 0.8 s
/// for its tests by native, and 2.5 to 3.0 s and 2.7 s by the default one; each `gate` builds once. So native stays,
/// though SwiftPM 6.4 says it is deprecated and prints so to the errors of each `swift test` with it.
package let gateBuild = ["--build-system", "native"]

/// What runs the steps is tested before it is trusted with them, in every run, before the record is read: its parts
/// are the record's, the gate's tests are not. Built here, as `gate` builds the program alone. A pass is recorded for
/// the gate folder's own tree, so a run with nothing changed there runs them no more.
private func refuseGateTestsThatFail(repository folder: String, say: (Line) -> Void) throws {
  let began = ContinuousClock.now
  let gate = "\(folder)/\(gateFolder)"
  let repository = try Repository(holding: folder)
  let entry = "\(try toolchain()): the gate's own tests"
  func gateTree() throws -> String? {
    let (tree, untrusted) = try repository.writeTree()
    return untrusted == nil ? try repository.subtree(of: tree, at: gateFolder) : nil
  }
  let before = try gateTree()
  if let before, try recordHolds(try repository.recordFile(of: before), entry: entry) {
    say(
      .passed("gate: its own tests passed for \(gateFolder)/ as it is, so they did not run again"))
    return
  }
  try passing(
    ["swift", "build", "--build-tests", "--quiet"] + gateBuild, in: gate,
    fix: "the gate's own tests do not build, so no part ran: mend the gate first")
  let counts = try swiftTests(package: gate, options: gateBuild)
  let (end, output) = try attempt(["swift", "test", "--skip-build"] + gateBuild, in: gate)
  do {
    try refuseSwiftTestsOtherThan(counts, end: end, output: output)
  } catch let refused as Refused {
    throw Refused("\(refused)\nthe gate's own tests failed, so no part ran: mend the gate first")
  }
  say(.passed("gate: its own tests passed (\(seconds(since: began))s)"))
  RunTimer.current?.step("\(ofTheGateItself)tests", since: began, passed: true)
  // what changed while they ran is not what passed
  if let before, try gateTree() == before {
    try add(entry, toRecord: try repository.recordFile(of: before))
    tellOfTheRecord("the gate's own tests", isOfTheGateItself: true)
  }
}

/// The commands the `gate` launcher handles itself before running a repository's gate, so a repository's command of
/// that name would never be reached.
package let launcherCommands = ["test-main"]

/// The commands every gate has from OneGate, which a gate's own are not named as.
let ownCommands = [
  "format", "gradle", "passed", "reads", "shipped", "simulator", "standard", "systems", "test",
  "times",
]

/// `gate gradle android testDebugUnitTest`: a Gradle task run by hand as a gate's `gradle(_:)` runs it, OneGate's init
/// script first, so it holds what gate test holds; there is no other way to give a hand run that script. The words
/// after the folder are Gradle's. Its output is the command's, and it ends with Gradle's status, or 128 and the
/// number of the signal that ended it.
private func gradleByHand(_ words: [String], repository: String, usage: String) throws -> Int32 {
  let wanted =
    "gate gradle takes the folder of a Gradle project, one that holds gradlew, and the words for it"
  guard let folder = words.first else { throw Refused("\(wanted), and was given none: \(usage)") }
  // a folder from the root, as the root's words name it, or a whole path
  let project = folder.hasPrefix("/") ? folder : "\(repository)/\(folder)"
  guard FileManager.default.isExecutableFile(atPath: "\(project)/gradlew") else {
    throw Refused("\(wanted), and \(folder) holds no gradlew that runs: \(usage)")
  }
  let started = gradle(Array(words.dropFirst()))
  let end = try during("the program \(named(started)) in \(folder)") {
    try Running(started, in: project).wait()
  }
  switch end {
  case .exited(let status): return status
  case .signaled(let signal): return 128 + signal
  case .stopped(let seconds):
    throw Refused(
      "\(named(started)) ran for \(seconds) s and was ended, with all it started: gate gradle gives a program no "
        + "longer, so run fewer tasks at once")
  }
}

private func commandRefusal(_ commands: [Command]) -> String? {
  let names = commands.map(\.name)
  if let owned = names.first(where: launcherCommands.contains) {
    return
      "a command of the gate is named \"\(owned)\", which the gate launcher owns and handles before any repository's "
      + "gate runs, so it would never be reached: name it another way"
  }
  if let taken = names.first(where: {
    ownCommands.contains($0)
      || $0.hasPrefix("-")
      || $0.isEmpty
  }) {
    return
      "a command of the gate is named \"\(taken)\", which is OneGate's own ("
      + ownCommands.map { "gate \($0)" }.joined(separator: ", ")
      + "), a flag's or none: name it another way; gate passed asks whether a commit passed on every system, and "
      + "recordedPass(of:repository:commit:) whether parts passed on this one; gate format lays out every language the standard checks, so a command that did that "
      + "alone goes"
  }
  if let twice = names.first(where: { name in names.filter { $0 == name }.count > 1 }) {
    return "two commands of the gate are named \(twice): name each once"
  }
  if let flag = commands.flatMap(\.flags).first(where: { !$0.hasPrefix("--") }) {
    return "the flag \(flag) of a command of the gate does not start with --: write it --\(flag)"
  }
  return nil
}

private func shape(_ command: Command) -> String {
  let all = command.words + command.flags.map { "[\($0)]" }
  return all.isEmpty ? "no word" : all.joined(separator: " ")
}

func usage(_ test: TestCommand, _ commands: [Command]) -> String {
  let testUsage =
    (["test", "[--all [--give-way] [--note]]"] + test.words).joined(separator: " ")
    + (TheGate.fromTheDescription ? ", \(TheGate.program) \(RunByHand.usage)" : "")
  let others = commands.map { command in
    ([command.name] + command.words + command.flags.map { "[\($0)]" }).joined(separator: " ")
  }
  let program = TheGate.program
  return "the gate's commands are \(program) "
    + ([
      testUsage, "format", "gradle <folder> <Gradle's words>",
      TheGate.fromTheDescription ? "passed [<commit>|\(RunByHand.here)]" : "passed [<commit>]",
      (["reads", "[--give-way]"] + test.words).joined(separator: " "),
      "shipped <folder>", simulatorUsage, "standard", "systems", "times",
    ] + (TheGate.fromTheDescription ? ["version"] : []) + others).joined(
      separator: ", \(program) ")
}
