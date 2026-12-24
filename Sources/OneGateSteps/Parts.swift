import Foundation

/// A system a gate runs on.
package enum GateSystem: String, Sendable, CaseIterable {
  case linux = "Linux"
  case macOS

  /// The one this process runs on.
  package static var current: GateSystem {
    #if os(macOS)
      .macOS
    #else
      .linux
    #endif
  }
}

package struct Part: Sendable {
  package let name: String
  package let system: GateSystem?
  /// Those of its steps that run on this system, and of what they rest on.
  package let kinds: Set<KindOfAStep>
  /// The tools OneGate starts for those.
  package let tools: Set<ToolOfAStep>
  /// What the times of its checks and steps go by.
  let clock: ClockOfBounds
  let work: @Sendable (Steps) throws(PartStopped) -> Void

  /// `on` is the one system that runs the part, nil when each does: the others say that they leave it to that one,
  /// where a part left out by `#if os(…)` is missed by nobody. `kinds` and `tools` have no default, as no other thing
  /// tells that one was left out: its steps would be skipped by a pass that a count raised since, or another tool, is to void.
  package init(
    _ name: String, on system: GateSystem? = nil, kinds: Set<KindOfAStep>,
    tools: Set<ToolOfAStep>, clock: @escaping ClockOfBounds = { .now },
    work: @escaping @Sendable (Steps) throws(PartStopped) -> Void
  ) {
    self.name = name
    self.system = system
    self.kinds = kinds
    self.tools = tools
    self.clock = clock
    self.work = work
  }
}

/// What a test step builds that ships, as a deploy takes it, and the test steps of its part that run on it after it: in
/// a run of `one-gate test --all` that passes, each of them passed after it, and the files are kept for the tree
/// (`one-gate shipped`). It is written with one suite at least.
package struct Shipped: Sendable {
  /// Paths from the repository's root, as the step leaves them.
  package let files: [String]
  let suites: [String]

  package init(_ files: [String], testedBy suites: [String]) {
    self.files = files
    self.suites = suites
  }
}

/// A file a step shipped, by its path from the repository's root, and its sha256 when the step passed.
package struct ShippedFile: Equatable, Sendable {
  package let path: String
  package let sha256: String

  package init(path: String, sha256: String) {
    self.path = path
    self.sha256 = sha256
  }
}

/// The files a step of a part shipped in a run of all, once its suites passed after it.
package struct ShippedFiles: Equatable, Sendable {
  package let step: String
  package let files: [ShippedFile]
}

package struct PartStopped: Error, CustomStringConvertible {
  package let description: String
  /// The entries it stopped at, none where a signal ended it.
  let at: [String]

  fileprivate init(_ description: String, at: String?) {
    self.init(description, atEach: at.map { [$0] } ?? [])
  }

  fileprivate init(_ description: String, atEach at: [String]) {
    self.description = description
    self.at = at
  }
}

package enum Line: Equatable, Sendable {
  case passed(String)
  case failed(String)
}

package final class Steps: ~Sendable {
  private let part: String
  private let system: GateSystem?
  private let running: StepsRun
  private let files: [String]
  private let root: String
  private let passes: StepPasses?
  private let clock: ClockOfBounds
  private let sayLine: (Line) -> Void
  private var ownFolder: String?
  /// After what the run's temporary folder was gone, as `<part>/<name>`, in this part or in one before it.
  fileprivate private(set) var temporaryFolderIsGoneAfter: String?
  /// What is said, once the part ends, of each check and step that left many entries in the run's temporary folder.
  fileprivate private(set) var saidOfWhatWasLeft: [String] = []
  fileprivate private(set) var failed: [String] = []
  fileprivate private(set) var skipped: [String] = []
  fileprivate private(set) var passed: [String] = []
  fileprivate private(set) var elsewhere: [(step: String, system: GateSystem)] = []
  /// Each test step called, run or not.
  fileprivate private(set) var steps: [String] = []
  /// Each test step that ships files, in every run, with its suites.
  fileprivate private(set) var shipsDeclared: [(step: String, suites: [String])] = []
  /// Each step that shipped files in a run of all, and how many steps had passed when it did.
  fileprivate private(set) var shipping: [(shipped: ShippedFiles, suites: [String], after: Int)] =
    []
  /// A step's program passed, and the step failed for a file it ships.
  fileprivate private(set) var failedForWhatShips = false

  fileprivate init(
    of part: Part, running: StepsRun, files: [String], root: String, passes: StepPasses?,
    temporaryFolderIsGoneAfter: String?, say: @escaping (Line) -> Void
  ) {
    self.temporaryFolderIsGoneAfter = temporaryFolderIsGoneAfter
    self.part = part.name
    system = part.system
    self.running = running
    self.files = files
    self.root = root
    self.passes = passes
    clock = part.clock
    self.sayLine = say
  }

  package var folder: String {
    get throws(PartStopped) {
      if let ownFolder { return ownFolder }
      let made = newFolder(for: part)
      do {
        _ = try temporaryFolderThatIsThere()
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: false)
      } catch {
        throw PartStopped("the part's folder \(made.path) cannot be made: \(error)", at: "folder")
      }
      ownFolder = made.path
      return made.path
    }
  }

  package func say(_ text: String) {
    sayLine(.passed("\(part): \(text)"))
  }

  /// The names in the run's temporary folder now, none where this process has none (`FolderOfTheRun.current`).
  private func namesLeft(by entry: String) -> NamesInAFolder {
    guard let folder = FolderOfTheRun.current, folder.isThere else { return NamesInAFolder() }
    do { return try NamesInAFolder(in: folder.path) } catch {
      saidOfWhatWasLeft.append(
        "what \(entry) left in the run's temporary folder is not counted: \(error)")
      return NamesInAFolder()
    }
  }

  private func note(whatIsLeftBy entry: String, since before: NamesInAFolder) {
    guard let folder = FolderOfTheRun.current,
      let said = namesLeft(by: entry).saidOfThoseLeft(since: before, in: folder.path)
    else { return }
    saidOfWhatWasLeft.append("\(entry) \(said)")
  }

  /// The work of a check or a step, which fails where the run's temporary folder is gone after it: all that runs later
  /// would have none, and is refused by that, named with the entry after which it was gone.
  private func inItsFolder<Made>(_ entry: String, _ work: () throws -> Made) throws -> Made {
    if let gone = goneTemporaryFolder(after: "what ran before \(entry)") { throw Refused(gone) }
    let made: Made
    do { made = try work() } catch {
      // the program's output went with it
      if !isInterrupted, let gone = goneTemporaryFolder(after: entry) {
        throw Refused("\(gone): \(error)")
      }
      throw error
    }
    if !isInterrupted, let gone = goneTemporaryFolder(after: entry) { throw Refused(gone) }
    return made
  }

  private func goneTemporaryFolder(after entry: String) -> String? {
    guard let folder = FolderOfTheRun.current, !folder.isThere else { return nil }
    let after = temporaryFolderIsGoneAfter ?? entry
    temporaryFolderIsGoneAfter = after
    return isGoneAndNotMadeAgain(folder.path, after: after)
  }

  /// The root of the checkout the parts run for.
  package var repository: String { root }

  fileprivate func removeFolder() -> (folder: String, why: String)? {
    guard let ownFolder, FileManager.default.fileExists(atPath: ownFolder) else { return nil }
    do {
      try OneGateSteps.removeFolder(ownFolder)
      tellOfTheEnd(deleted: "the folder \(ownFolder)")
      return nil
    } catch {
      let amiss = keep(ownFolder)
      tellOfTheEnd(left: "the folder \(ownFolder), which cannot be removed: \(error)")
      return (ownFolder, "\(error)\(amiss)")
    }
  }

  @discardableResult
  package func check<Made>(_ name: String, _ work: () throws -> Made) throws(PartStopped) -> Made {
    if let why = nameRefusal(name, of: "check") { throw PartStopped(why, at: name) }
    let time = TimeOfAStep(by: clock)
    let killed = killedForMemory()
    let there = namesLeft(by: name)
    defer { note(whatIsLeftBy: name, since: there) }
    let made: Made
    do {
      try refuseIfInterrupted()
      made = try inItsFolder("\(part)/\(name)") {
        try TimeOfAStep.$current.withValue(time) {
          try during("the check \(part)/\(name)", work)
        }
      }
      try refuseIfInterrupted()
    } catch {
      if isInterrupted { throw PartStopped("\(error)", at: nil) }
      RunTimer.current?.step("\(part)/\(name)", took: time, passed: false)
      let memory = memoryKillsSaid(before: killed, after: killedForMemory())
      throw PartStopped(
        "\(name) failed after \(time.said): \(error)\(memory)", at: name)
    }
    RunTimer.current?.step("\(part)/\(name)", took: time, passed: true)
    sayLine(.passed("\(part): \(name) passed (\(time.said))"))
    passed.append(name)
    return made
  }

  /// Checks of which none rests on one before it: each runs whatever the others found, so that one run shows every
  /// failure of them, told after those that passed, and the part stops there.
  func checks(_ all: [(name: String, work: () throws -> Void)]) throws(PartStopped) {
    var failed: [PartStopped] = []
    for one in all {
      do {
        try check(one.name, one.work)
      } catch {
        if isInterrupted { throw error }
        failed.append(error)
      }
    }
    guard let last = failed.popLast() else { return }
    for one in failed { sayLine(.failed("\(part): \(one)")) }
    throw PartStopped(last.description, atEach: failed.flatMap(\.at) + last.at)
  }

  /// `onlyInAll` is for a step too slow for each commit, or one that takes another machine: `one-gate test` skips it, but
  /// where it failed for the last commit, so that its mend is tried. `ships` names the files the step builds that a
  /// deploy takes, kept by a run of `one-gate test --all` that passed. `says` is what the description says of the step and
  /// of those it rests on, which is read too, as a change of them is a change of what it does; nothing of a step written
  /// in Swift, as the tests' are. `kinds` are that of its entry and those of what it rests on, whose counts its pass is
  /// of, and `tools` those OneGate starts for them: they have no default, as a step recorded under another kind than its own
  /// would tell of it nowhere.
  @discardableResult
  package func step<Made>(
    _ name: String, of kinds: Set<KindOfAStep>, with tools: Set<ToolOfAStep>,
    on system: GateSystem? = nil, reads: [String]? = nil, onlyInAll: Bool = false,
    ships: Shipped? = nil,
    saying says: String = "", _ work: () throws -> Made
  ) throws(PartStopped) -> Made? {
    if let why = nameRefusal(name, of: "test step") { throw PartStopped(why, at: name) }
    steps.append(name)
    if let ships {
      try refuseWhatShipsWrong(ships, of: name)
      shipsDeclared.append((name, ships.suites))
    }
    if let reads {
      if reads.isEmpty {
        throw PartStopped(
          "the test step \(name) declares that it reads no path: name the paths it reads, or write \"always-runs\": true "
            + "in place of \"reads\"", at: name)
      }
      // one that names no file would never be seen to change; ./a and /a name none, as git lists every file from the
      // root, with no prefix
      for path in reads where !files.contains(where: { isInside($0, folder: path) }) {
        throw PartStopped(
          "the test step \(name) reads \(path), which names no file of the repository: name a file or folder "
            + "from its root, as git ls-files prints them", at: name)
      }
    }
    if onlyInAll, reads == nil {
      throw PartStopped(
        "the test step \(name) runs in one-gate test --all alone and declares no reads, which its last end is kept for: "
          + "name the paths it reads", at: name)
    }
    if let system, let partSystem = self.system, system != partSystem {
      throw PartStopped(
        "the test step \(name) is for \(system.rawValue) in a part for \(partSystem.rawValue) alone, so it runs on "
          + "none: take \"only-on\" out of the part, or out of the step", at: name)
    }
    if let system, system != .current {
      leave(name, to: system)
      return nil
    }
    let read = reads.map { paths in
      paths.filter { path in files.contains { isInside($0, folder: path) } }
    }
    let recorded = read.map {
      StepOfARecord(name: "\(part)/\(name)", kinds: kinds, tools: tools, paths: $0, says: says)
    }
    if case .changed(let since, let runningAgain) = running, let read, let recorded,
      !runningAgain.contains(recorded.name)
    {
      let end = try known(name) { try passes?.lastEnd(of: recorded) }
      let why: String? =
        if let end {
          // where it failed, whatever changed since the last pass of all: that run may have been the one it failed
          end.passed
            ? "it passed for the files it reads, by OneGate \(end.version)"
              + (try known(name) {
                try passes?.saidOfThoseNotFound(of: recorded, goingBy: end.tools) ?? ""
              }) : nil
        } else if onlyInAll {
          try known(name, { try passes?.failedForTheLastCommit(recorded) }) == true
            ? nil : "it runs in one-gate test --all alone"
        } else if let last = try known(name, { try lastPass(serving: recorded, of: since) }),
          !last.changedWhatIsRead(by: read)
        {
          "nothing it reads changed since \(last.commit), the last commit every step passed for, by OneGate "
            + last.version
            + (try known(name) {
              try passes?.saidOfThoseNotFound(of: recorded, goingBy: last.tools) ?? ""
            })
        } else {
          nil
        }
      if end == nil, why == nil, !onlyInAll,
        let raised = try known(
          name,
          {
            try passes?.whyAPassOfBeforeIsNone(
              recorded, lastPass: since.first { !$0.changedWhatIsRead(by: read) })
          })
      {
        sayLine(.passed("\(part): \(name) \(raised)"))
      }
      if let why {
        sayLine(.passed("\(part): \(name) skipped: \(why)"))
        skipped.append(name)
        return nil
      }
    }
    if let recorded { try sayWhyItsPassServesNone(recorded, name, hasPassed: false) }
    if let ships, case .all = running { try refuseWhatCannotShip(ships, of: name) }
    let time = TimeOfAStep(by: clock)
    let killed = killedForMemory()
    let beganAt = Date().timeIntervalSince1970
    let there = namesLeft(by: name)
    defer {
      note(whatIsLeftBy: name, since: there)
      if case .traced(let noted) = running {
        do {
          try noted.note(
            StepRan(
              part: part, step: name, reads: read, began: beganAt,
              ended: Date().timeIntervalSince1970))
        } catch { sayLine(.failed("\(part): \(name) is not noted for one-gate reads: \(error)")) }
      }
    }
    do {
      try refuseIfInterrupted()
      let made = try inItsFolder("\(part)/\(name)") {
        try TimeOfAStep.$current.withValue(time) {
          try during("the step \(part)/\(name)", work)
        }
      }
      try refuseIfInterrupted()
      var shipped: [ShippedFile]?
      if let ships, case .all = running {
        do { shipped = try hashShipped(ships) } catch {
          failedForWhatShips = true
          throw error
        }
      }
      RunTimer.current?.step("\(part)/\(name)", took: time, passed: true)
      sayLine(.passed("\(part): \(name) passed (\(time.said))"))
      if let shipped, let ships {
        shipping.append(
          (ShippedFiles(step: name, files: shipped), ships.suites, after: passed.count + 1))
      }
      passed.append(name)
      if let recorded {
        try passes?.note(recorded, passed: true)
        try sayWhyItsPassServesNone(recorded, name, hasPassed: true)
      }
      return made
    } catch {
      if isInterrupted { throw PartStopped("\(error)", at: nil) }
      RunTimer.current?.step("\(part)/\(name)", took: time, passed: false)
      let memory = memoryKillsSaid(before: killed, after: killedForMemory())
      sayLine(
        .failed("\(part): \(name) failed after \(time.said): \(error)\(memory)"))
      if case .all(let since) = running, let read, let recorded,
        let last = try known(name, { try lastPass(serving: recorded, of: since) }),
        !last.changedWhatIsRead(by: read),
        // where a tool is not found it may fail for that alone, whatever it reads
        try known(name, { try passes?.isMissingATool(recorded) }) != true
      {
        sayLine(
          .failed(
            "\(part): \(name) reads none of the files changed since \(last.commit), the last commit every step "
              + "passed for, so each run of the changed steps since skipped it: when its failure comes from a file "
              + "of those, add the path its test reads to its reads"))
      }
      failed.append("\(part)/\(name)")
      if let recorded { try known(name) { try passes?.note(recorded, passed: false) } }
      return nil
    }
  }

  /// The newest of `all` that serves the step: by another's counts it may have passed for less, or with another tool. With
  /// no passes to ask of a tool, one serves no step that has any.
  private func lastPass(serving step: StepOfARecord, of all: [LastPass]) throws -> LastPass? {
    try all.first {
      try passes?.serves($0, step)
        ?? (step.tools.isEmpty && $0.counts.serve(step.kinds, by: countsOfSteps))
    }
  }

  private func sayWhyItsPassServesNone(_ step: StepOfARecord, _ name: String, hasPassed: Bool)
    throws(PartStopped)
  {
    let whys = try known(name) {
      try passes?.whyItsPassServesNone(step, hasPassed: hasPassed) ?? []
    }
    for why in whys {
      sayLine(.passed("\(part): \(name): \(why) (said of the first step alone)"))
    }
  }

  /// What the records and the tools answer of a step, whose part stops where they give none.
  private func known<Answer>(_ step: String, _ look: () throws -> Answer) throws(PartStopped)
    -> Answer
  {
    do { return try look() } catch {
      throw PartStopped(
        "what the test step \(step) passed for before is not known: \(error)",
        at: isInterrupted ? nil : step)
    }
  }

  /// A check or a step of the description that another system runs: said, and named in the record as left to it.
  func leave(_ name: String, to system: GateSystem) {
    sayLine(.passed("\(part): \(name) not run here, as it is left to \(system.rawValue)"))
    elsewhere.append((name, system))
  }

  /// A step that cannot run, for a reason of another entry: the part fails by it too.
  func fail(_ name: String, _ why: String) {
    sayLine(.failed("\(part): \(name) \(why)"))
    // a step of the part all the same, which another may name as its suite
    steps.append(name)
    failed.append("\(part)/\(name)")
  }
}

extension Steps {
  fileprivate func refuseWhatShipsWrong(_ ships: Shipped, of name: String) throws(PartStopped) {
    if ships.files.isEmpty {
      throw PartStopped(
        "the test step \(name) ships no file: name the files it builds that a deploy takes",
        at: name)
    }
    for path in ships.files where !isAPathFromTheRoot(path) {
      throw PartStopped(
        "the test step \(name) ships \(path), which is no path from the repository's root: write it as the step "
          + "leaves it there, as server/.build/release/server", at: name)
    }
    for suite in ships.suites {
      if let why = nameRefusal(suite, of: "test step") { throw PartStopped(why, at: name) }
      if suite == name {
        throw PartStopped(
          "the test step \(name) ships files tested by itself: name a later step of the part that tests them",
          at: name)
      }
    }
  }

  /// In a run of all, which keeps them, before the step's work: what ships is named by the tree, so the run reads no
  /// file git ignores, and the files are ignored by git, as a file the tree holds that the build writes is no longer
  /// the tree's once it has. The same Dockerfile names those reads for Linux, so a run on macOS, which reads them
  /// without it, ships nothing either.
  fileprivate func refuseWhatCannotShip(_ ships: Shipped, of name: String) throws(PartStopped) {
    do {
      let ignored = try readsNamed(repository: root)
      if !ignored.isEmpty {
        throw Refused(
          "the test step \(name) ships files, and \(containerFile) gives the run \(ignored.joined(separator: " ")) by "
            + "LABEL \(labelOfReads), which git ignores: what it builds from them is named by no tree, so it ships "
            + "none; take \"ships\" out of the step in \(descriptionFile), or the LABEL out of \(containerFile)"
        )
      }
      for path in ships.files where try !gitIgnores(path) {
        throw Refused(
          "the test step \(name) ships \(path), which git does not ignore: a file the tree holds changes the tree "
            + "when the build writes it, so add /\(path) to .gitignore and take it out of the tree, git rm --cached "
            + "\(path)")
      }
    } catch {
      throw PartStopped("\(error)", at: name)
    }
  }

  /// Whether git ignores the path, asked of each folder it is in from the root, then of the path: git asks about no path
  /// past a link, and SwiftPM's .build/release is one. A folder's own pattern (out/) takes a folder named with its last
  /// slash, there or not yet built; a link is asked as a file.
  private func gitIgnores(_ path: String) throws -> Bool {
    let parts = path.split(separator: "/").map(String.init)
    for count in 1...parts.count {
      let prefix = parts.prefix(count).joined(separator: "/")
      let linked = try isLink("\(root)/\(prefix)")
      let asked = count < parts.count && !linked ? "\(prefix)/" : prefix
      let (end, said) = try attempt(git(["check-ignore", "--quiet", asked]), in: root)
      if end == .exited(0) { return true }
      guard end == .exited(1) else {
        throw Refused(
          "git cannot tell whether it ignores \(asked), of the shipped \(path): \(said.asOneLog)")
      }
    }
    return false
  }

  /// What the step left of the files it ships, hashed as it passed: refused where one is missing or a folder.
  fileprivate func hashShipped(_ ships: Shipped) throws -> [ShippedFile] {
    try ships.files.map { path in
      guard FileManager.default.fileExists(atPath: "\(root)/\(path)") else {
        throw Refused("it ships \(path), which it did not make: name the files its build leaves")
      }
      if isFolder("\(root)/\(path)") {
        throw Refused(
          "it ships \(path), which is a folder: name each file in it that a deploy takes")
      }
      return ShippedFile(path: path, sha256: try sha256(of: "\(root)/\(path)"))
    }
  }
}

package func seconds(since began: ContinuousClock.Instant) -> Int64 {
  (ContinuousClock.now - began).components.seconds
}

/// The gate's lines list names with spaces between, a part's with its own after a slash, and the record the parts'.
package func nameRefusal(_ name: String, of kind: String) -> String? {
  // by scalars: a mark that combines with a slash makes a Character no slash is equal to
  guard
    name.isEmpty || name.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0 == "/" })
  else { return nil }
  return
    "the \(kind) name \"\(name)\" is empty or holds a space or a slash: join its words with -, as the gate's "
    + "lines list names with spaces between, a part's with its own after a slash"
}

/// Whether what a step builds is named by a path under the repository's root.
func isAPathFromTheRoot(_ path: String) -> Bool {
  !path.isEmpty && !path.hasPrefix("/") && !path.split(separator: "/").contains("..")
}

/// By bytes, as git lists them: a mark that combines with the slash before it makes no other folder.
package func isInside(_ path: String, folder: String) -> Bool {
  var folder = Array(folder.utf8)
  while folder.last == UInt8(ascii: "/") { folder.removeLast() }
  let bytes = Array(path.utf8)
  return bytes == folder
    || (bytes.starts(with: folder) && bytes.dropFirst(folder.count).first == UInt8(ascii: "/"))
}

/// `sinceLastPass` are the last commits every step passed for, one for each counts such a pass was given by, the newest
/// first; none where none is known.
package enum StepsRun: Sendable {
  case all(sinceLastPass: [LastPass])
  /// With `runningAgain` each step named there, as `<part>/<step>`, whatever changed.
  case changed(sinceLastPass: [LastPass], runningAgain: Set<String> = [])
  /// Every step, its time noted for `one-gate reads`.
  case traced(StepsNoted)
  /// Every step, for work under way: nothing is recorded.
  case byHand
}

extension LastPass {
  /// Whether one of `reads` changed since, or what describes the step.
  fileprivate func changedWhatIsRead(by reads: [String]) -> Bool {
    changed.contains { path in
      (reads + [descriptionFile]).contains { isInside(path, folder: $0) }
    }
  }
}

/// `ends` says how the parts that did not pass ended, and `named` those of its words that name a check or a step.
/// `passed` are the steps and the checks that ran and passed, each as `<part>/<name>`; `needARunOfAll` is as
/// `WhereAGateStopped.parts` has it.
package func runParts(
  _ parts: [Part], running: StepsRun, files: [String], root: String = "",
  passes: StepPasses? = nil, say: @escaping (Line) -> Void
) throws -> (
  ends: [String], named: [String], passed: [String], skipped: [String],
  elsewhere: [(name: String, system: GateSystem)],
  shipped: [ShippedFiles], needARunOfAll: Bool
) {
  var shipped: [ShippedFiles] = []
  var failed: [String] = []
  var passed: [String] = []
  var needARunOfAll = false
  var skipped: [String] = []
  var elsewhere: [(name: String, system: GateSystem)] = []
  var left: [String] = []
  var ends: [String] = []
  var temporaryFolderIsGoneAfter: String?
  for part in parts {
    if let system = part.system, system != .current {
      say(.passed("\(part.name): not run here, as it is left to \(system.rawValue)"))
      elsewhere.append((part.name, system))
      continue
    }
    let steps = Steps(
      of: part, running: running, files: files, root: root, passes: passes,
      temporaryFolderIsGoneAfter: temporaryFolderIsGoneAfter, say: say)
    var stopped: PartStopped?
    do {
      try part.work(steps)
    } catch {
      stopped = error
    }
    temporaryFolderIsGoneAfter = steps.temporaryFolderIsGoneAfter
    for left in steps.saidOfWhatWasLeft { say(.passed("\(part.name): \(left)")) }
    let unremoved = steps.removeFolder()
    // said though a signal ended the run: the folder is left either way
    if let unremoved {
      say(
        .failed("\(part.name): \(unremoved.folder) cannot be removed: \(unremoved.why): delete it"))
      left.append(unremoved.folder)
    }
    // a signal after the part's last step, in a check or a defer, ends the run before the next part
    try refuseIfInterrupted()
    failed += steps.failed
    passed += steps.passed.map { "\(part.name)/\($0)" }
    if steps.failedForWhatShips || unremoved != nil { needARunOfAll = true }
    if let stopped {
      say(.failed("\(part.name): \(stopped)"))
      ends.append("stopped at \(stopped.at.map { "\(part.name)/\($0)" }.joined(separator: " "))")
      break
    }
    let (untested, isForWhatShips) = try shippedUntested(
      by: steps, of: part.name, root: root, into: &shipped, say: say)
    failed += untested
    if isForWhatShips { needARunOfAll = true }
    skipped += steps.skipped.map { "\(part.name)/\($0)" }
    elsewhere += steps.elsewhere.map { ("\(part.name)/\($0.step)", $0.system) }
    if steps.failed.isEmpty, untested.isEmpty, unremoved == nil {
      say(.passed("\(part.name): \(summary(passed: steps.passed, skipped: steps.skipped))"))
    }
  }
  if !failed.isEmpty {
    ends.append("\(failedAt) \(failed.joined(separator: " "))")
  }
  let named = ends
  ends += left.map { "left \($0), which cannot be removed: delete it" }
  return (ends, named, passed, skipped, elsewhere, shipped, needARunOfAll)
}

/// The steps of the part whose shipped files no suite of theirs tested as they ship, each said; what the others shipped
/// goes into `shipped`. A suite is a test step of the part, in every run; in a run of all it passed after the step,
/// and the files are as the step left them, and no other step ships the same path. `isForWhatShips` is false where each
/// is told for a suite alone that failed itself, which a run of the steps that failed shows again.
private func shippedUntested(
  by steps: Steps, of part: String, root: String, into shipped: inout [ShippedFiles],
  say: (Line) -> Void
) throws -> (steps: [String], isForWhatShips: Bool) {
  var untested: [String] = []
  var isForWhatShips = false
  for (step, suites) in steps.shipsDeclared {
    let named = suites.filter { !steps.steps.contains($0) }
    if !named.isEmpty {
      say(
        .failed(
          "\(part): \(step) ships files tested by \(named.joined(separator: " ")), which is no test step of \(part): "
            + "name the steps of \(part) that run on them"))
      untested.append("\(part)/\(step)")
    }
  }
  for (made, suites, after) in steps.shipping where !untested.contains("\(part)/\(made.step)") {
    let paths = made.files.map(\.path).joined(separator: " ")
    let notAfter = suites.filter { !steps.passed.dropFirst(after).contains($0) }
    let changed = try made.files.filter { file in
      try sha256(ofWhatIsLeftOf: file.path, in: root) != file.sha256
    }
    let twice = made.files.filter { file in
      shipped.contains { $0.files.contains { $0.path == file.path } }
    }
    let why =
      if !notAfter.isEmpty {
        "tested by \(notAfter.joined(separator: " ")), which did not pass after it in this run: name the steps of "
          + "\(part) that run on them after it"
      } else if !changed.isEmpty {
        "and a later step of \(part) changed \(changed.map(\.path).joined(separator: " ")) after it passed: let no "
          + "step after it write what it ships"
      } else if !twice.isEmpty {
        "and an earlier step ships \(twice.map(\.path).joined(separator: " ")) too: let one step ship each file"
      } else {
        String?.none
      }
    guard let why else {
      shipped.append(made)
      continue
    }
    say(.failed("\(part): \(made.step) ships \(paths) \(why)"))
    untested.append("\(part)/\(made.step)")
    if !changed.isEmpty || !twice.isEmpty
      || !notAfter.allSatisfy({ steps.failed.contains("\(part)/\($0)") })
    {
      isForWhatShips = true
    }
  }
  return (untested, isForWhatShips)
}

/// How an end of a run begins that names the steps that failed, each a word after it.
package let failedAt = "failed at"

package let leftMark = "; left to "

/// The end of a gate's last line, and of its record: what it did not run, by the system it is left to; empty when it left nothing.
package func leftToAnother(_ elsewhere: [(name: String, system: GateSystem)]) -> String {
  guard let system = elsewhere.first?.system else { return "" }
  return "\(leftMark)\(system.rawValue): \(elsewhere.map(\.name).joined(separator: " "))"
}

func summary(passed: [String], skipped: [String]) -> String {
  let said = [
    passed.isEmpty ? nil : "passed \(passed.joined(separator: " "))",
    skipped.isEmpty ? nil : "skipped \(skipped.joined(separator: " "))",
  ].compactMap { $0 }
  return said.isEmpty ? "passed, with no check or test step" : said.joined(separator: "; ")
}
