import Foundation

/// How a step ended, as a line of its record says it: by which OneGate, for which system, Swift and counts, and for what,
/// the ids of what it reads and what `one-gate.json` says of it. The tools it ran with follow the Swift.
struct StepEnd: Equatable {
  let passed: Bool
  let version: String
  /// The first digits of the program's SHA-256 (`hashOfTheProgram`), by which no pass is refused.
  let program: String
  /// `Linux, Swift 6.4.3`.
  let on: String
  /// `web/unit's node v22.1.0`, of what OneGate starts for it and what it rests on (`ToolOfAStep`).
  let tools: Set<String>
  let counts: CountsWritten
  let what: String

  private static let marks = [(true, "passed by OneGate "), (false, "failed by OneGate ")]

  init(
    passed: Bool, version: String, program: String, on: String, tools: Set<String>,
    counts: CountsWritten,
    what: String
  ) {
    self.passed = passed
    self.version = version
    self.program = program
    self.on = on
    self.tools = tools
    self.counts = counts
    self.what = what
  }

  /// Nil of a line of a OneGate that kept no counts, whose pass serves nothing.
  init?(line: String) {
    guard let (passed, mark) = Self.marks.first(where: { line.hasPrefix($1) }) else { return nil }
    // what it passed for may hold a colon too, and is the rest
    let parts = line.dropFirst(mark.count).split(separator: ": ", maxSplits: 2)
    guard parts.count == 3, let build = parts[0].wholeMatch(of: /(\S+) \((\w+)\)/),
      let from = parts[1].range(of: ", \(CountsWritten.beginning)"),
      let counts = CountsWritten(parts[1][from.lowerBound...].dropFirst(2))
    else { return nil }
    // the system, the Swift, and each tool
    let on = parts[1][..<from.lowerBound].components(separatedBy: ", ")
    self.init(
      passed: passed, version: String(build.1), program: String(build.2),
      on: on.prefix(2).joined(separator: ", "),
      tools: Set(on.dropFirst(2)), counts: counts, what: String(parts[2]))
  }

  var line: String {
    let mark = passed ? Self.marks[0].1 : Self.marks[1].1
    let on = ([self.on] + tools.sorted()).joined(separator: ", ")
    return "\(mark)\(version) (\(program)): \(on), \(counts): \(what)"
  }

  /// Whether this one, which came later, is a pass that ends `failure`: for the same files and counts, on the system, with
  /// the Swift and with the tools that it came with. A tool that the failure names no version of, as one that was not found, is
  /// told by none: the pass is with any.
  func ends(_ failure: StepEnd) -> Bool {
    passed && !failure.passed && on == failure.on && counts == failure.counts
      && what == failure.what && areTools(tools, thoseOfAFailureWith: failure.tools)
  }
}

/// A step, a check that has `"reads"` or the list of a package's tests, as its passes are looked for and recorded: for
/// what, by which counts and with which tools. `isACheck` has no default, as the lines said of the two differ.
struct StepOfARecord {
  /// `<part>/<step>`.
  let name: String
  let isACheck: Bool
  /// Its own kind and those of what it rests on, and the tools of those.
  let kinds: Set<KindOfAStep>
  let tools: Set<ToolOfAStep>
  let paths: [String]
  /// What `one-gate.json` says of it, in one line.
  let says: String
}

/// How each test step and each check that has `"reads"` ended, and for what: the ids git gives the paths it reads, and
/// what `one-gate.json` says of it, on this system with this Swift and the tools it runs, by the counts of what every
/// step, one of its kind and those it rests on go through (`countsOfSteps`). So a step that passed runs once for the
/// same files, on whatever branch or worktree of the clone, after another step's failure and under a later OneGate that
/// holds it to the same too, and one that failed, on whatever system and with whatever tools, runs until it passed here or
/// with those tools (`StepEnd.ends`). In git's folder, as the trees' passes are, a
/// file for each step in a folder for each part, a line for each end, the newest last.
package final class StepPasses: ~Sendable {
  private let repository: Repository
  private let folder: String
  private let on: String
  private let version: String
  private let program: String
  let counts: CountsOfSteps
  private let versions: VersionsOfTools
  private let ids: [String: String]
  /// False in a second try, whose failures alone are recorded.
  private let isRecordingPasses: Bool
  /// What `idsOfHEAD` answered, nil while no step has asked.
  private var idsOfHEADRead: [String: String]??
  private var ended: [(step: StepOfARecord, end: StepEnd)] = []
  /// What was said of a count that was raised or went back, and of a tool that is another or of no known version.
  private var saidToRunAgain: Set<String> = []

  /// `on` is the system and the Swift, `Linux, Swift 6.4.3`, and `versions` answers for the other tools. `program` is
  /// `hashOfTheProgram`.
  package init(
    of tree: String, in repository: Repository, on: String, asking versions: VersionsOfTools,
    program: String,
    recordingPasses: Bool,
    version: String = oneGateVersion, counts: CountsOfSteps = countsOfSteps
  ) throws {
    self.repository = repository
    isRecordingPasses = recordingPasses
    self.on = on
    self.version = version
    self.program = program
    self.counts = counts
    self.versions = versions
    folder = try repository.recordFile(of: "steps")
    ids = try repository.ids(in: tree)
  }

  /// How the step ended when it last ran for the files it reads as they are, by the counts of now, and, where it passed,
  /// on this system with the tools of now; nil when it never did, and where it passed with a tool whose version was not known.
  func lastEnd(of step: StepOfARecord) throws -> StepEnd? {
    guard let what = what(step, in: ids), let end = try lastEnd(of: step, for: what) else {
      return nil
    }
    // it may have been with another version than runs now
    return end.passed && end.tools.contains(where: isOfNoVersion) ? nil : end
  }

  /// Whether the step failed when it last ran for the files it reads as the last commit holds them: what changed since
  /// may be its mend. Its newest end may be of another branch's files.
  func failedForTheLastCommit(_ step: StepOfARecord) throws -> Bool {
    guard let ids = try idsOfHEAD(), let what = what(step, in: ids) else { return false }
    return try lastEnd(of: step, for: what)?.passed == false
  }

  /// Read once; nil when there is no commit yet.
  private func idsOfHEAD() throws -> [String: String]? {
    if let idsOfHEADRead { return idsOfHEADRead }
    let ids = try repository.tree(of: "HEAD").map(repository.ids(in:))
    idsOfHEADRead = .some(ids)
    return ids
  }

  /// Whether a whole run's pass serves the step: by its counts, and with each tool of its.
  func serves(_ pass: LastPass, _ step: StepOfARecord) throws -> Bool {
    try pass.counts.serve(step.kinds, by: counts)
      && versions.here(step.tools).areServed(byAPassWith: pass.tools)
  }

  /// The end of the line of a step that is skipped by a pass with `tools`.
  func saidOfThoseNotFound(of step: StepOfARecord, goingBy tools: Set<String>) throws -> String {
    try versions.here(step.tools).saidOfThoseNotFound(goingBy: tools)
  }

  /// Whether a tool of the step is not found here.
  func isMissingATool(_ step: StepOfARecord) throws -> Bool {
    try !versions.here(step.tools).notFound.isEmpty
  }

  /// Why the pass that the step may come to now serves no later run, each tool told once in a run: a version that is not
  /// known, before it runs (`hasPassed` is false), as it runs for that whatever it passed for; and once it passed all the
  /// same, a tool that is not found here, as where the program it is `"under"` brings it.
  func whyItsPassServesNone(_ step: StepOfARecord, hasPassed: Bool) throws -> [String] {
    let here = try versions.here(step.tools)
    let whys =
      hasPassed
      ? here.notFound.sorted().map {
        "its pass serves no later run, as \($0) is not found here, so with which version it passed is not known"
      }
      : here.unknown.sorted { $0.key < $1.key }.map {
        "it runs whatever it passed for, and its pass serves no later run, as the version of \($0) is not known: \($1)"
      }
    return whys.filter { saidToRunAgain.insert($0).inserted }
  }

  /// Why a step that has no end by the counts and the tools of now runs, where it would be skipped by a pass of before had
  /// no count been raised or gone back since and no tool been another: by its own last end, or, with none kept, by `lastPass`, the
  /// newest commit every step passed for since which nothing it reads changed. Nil where it runs for another reason, and
  /// where the reason is said already.
  func whyAPassOfBeforeIsNone(_ step: StepOfARecord, lastPass: LastPass?) throws -> String? {
    guard let what = what(step, in: ids) else { return nil }
    let own = try ends(of: step).last { $0.on == on && $0.what == what }
    // one that failed is to run whatever the counts are
    if own?.passed == false { return nil }
    guard
      let (counts, tools, version) = own.map({ ($0.counts, $0.tools, $0.version) })
        ?? lastPass.map({ ($0.counts, $0.tools, $0.version) })
    else { return nil }
    let others = try versions.here(step.tools).differences(from: tools)
    let whys = (self.counts.changed(since: counts, for: step.kinds) + others)
      .filter { saidToRunAgain.insert($0).inserted }
    if whys.isEmpty { return nil }
    return
      "runs again, though nothing it reads changed since it passed by OneGate \(version), as "
      + whys.joined(separator: "; and ") + " (said of the first step alone that runs for it)"
  }

  func note(_ step: StepOfARecord, passed: Bool) throws {
    guard !passed || isRecordingPasses, let what = what(step, in: ids) else { return }
    let end = StepEnd(
      passed: passed, version: version, program: program, on: on,
      tools: try versions.here(step.tools).written,
      counts: counts.written(of: step.kinds), what: what)
    ended.append((step, end))
  }

  private func ends(of step: StepOfARecord) throws -> [StepEnd] {
    try OneGateSteps.ends(inRecord: "\(folder)/\(step.name)")
  }

  /// The newest failure that no later pass ended, or the newest pass of this machine's, whichever is later. A failure counts
  /// whatever system, Swift and tools it came with, as that of a whole run's container, which has its own (`takeFailures`).
  /// It is ended by a later pass with those of now, and by one with those it came with (`StepEnd.ends`), as the container's of a later
  /// whole run, which is no pass of this machine's.
  private func lastEnd(of step: StepOfARecord, for what: String) throws -> StepEnd? {
    let (tools, counts) = (try versions.here(step.tools), counts.written(of: step.kinds))
    var laterPasses: [StepEnd] = []
    for end in try ends(of: step).reversed() where end.counts == counts && end.what == what {
      if end.passed {
        if end.on == on && tools.are(those: end.tools) { return end }
        laterPasses.append(end)
      } else if !laterPasses.contains(where: { $0.ends(end) }) {
        return end
      }
    }
    return nil
  }

  /// Records the ends noted, but of a step whose files changed while the gate ran. Answers the look at the files it took
  /// for that, nil where no end was noted. One whose record cannot be read or written keeps no other from its own: what
  /// is thrown then names each such, once all the others are recorded.
  package func record() throws -> LookAtTheFiles? {
    if ended.isEmpty { return nil }
    let look = try repository.writeTree()
    if look.untrustedBecause != nil { return look }
    let now = try repository.ids(in: look.id)
    var notRecorded: [String] = []
    for (step, end) in ended where what(step, in: now) == end.what {
      do {
        if try ends(of: step).last == end { continue }
        try append(end.line, to: "\(folder)/\(step.name)")
      } catch {
        notRecorded.append("\(step.name): \(error)")
        continue
      }
      if end.passed { tellOfTheRecord("the \(step.isACheck ? "check" : "step") \(step.name)") }
    }
    if !notRecorded.isEmpty { throw Refused(notRecorded.joined(separator: "\n")) }
    return look
  }

  /// Nil when one of the paths is not in the tree.
  private func what(_ step: StepOfARecord, in ids: [String: String]) -> String? {
    var read: [String] = []
    for path in Set(step.paths.map(withoutEndingSlashes)).sorted() {
      guard let id = ids[path] else { return nil }
      read.append("\(path)=\(id)")
    }
    return "\(read.joined(separator: " ")) by \(step.says)"
  }
}

/// The ends in the file of a step's record. None where nothing stands at its place alone: a step that failed when it last
/// ran would else be taken for one that never ran, and skipped by an older pass.
private func ends(inRecord record: String) throws -> [StepEnd] {
  let text: String?
  do throws(NotRead) { text = try textInUTF8(ofFile: record) } catch {
    if error.isGone { return [] }
    throw error
  }
  guard let text else {
    throw Refused(
      "\(record) is no text in UTF-8: delete it, rm \(quotedForTheShell(record)), and the step runs again"
    )
  }
  return text.split(separator: "\n").compactMap { StepEnd(line: String($0)) }
}

/// How each step ended when it last ran in `copy`, a clone with records of its own, by its name, `<part>/<step>`.
private func lastEnds(in copy: Repository) throws -> [(step: String, end: StepEnd)] {
  let folder = try copy.recordFile(of: "steps")
  guard FileManager.default.fileExists(atPath: folder) else { return [] }
  return try FileManager.default.subpathsOfDirectory(atPath: folder).sorted()
    .filter { !isFolder("\(folder)/\($0)") }
    .compactMap { step in
      try ends(inRecord: "\(folder)/\(step)").last.map { (step, $0) }
    }
}

/// Adds to the records of `repository` each step that failed when it last ran in `copy`, a clone of it with records of its
/// own, and answers their names, as `<part>/<step>`: a run of the changed steps here goes by a failure until a pass ends it
/// (`StepEnd.ends`).
package func takeFailures(from copy: Repository, into repository: Repository) throws -> [String] {
  let ours = try repository.recordFile(of: "steps")
  let failed = try lastEnds(in: copy).filter { !$0.end.passed }
  for (step, end) in failed { try append(end.line, to: "\(ours)/\(step)") }
  return failed.map(\.step)
}

/// Adds to the records of `repository` the pass of each step that passed when it last ran in `copy`, where it ends a failure
/// that stands in these records, and answers their names, as `<part>/<step>`. Of every other step nothing is added, so that
/// the records do not grow by each whole run.
package func takePassesThatEndAFailure(
  from copy: Repository, into repository: Repository
) throws -> [String] {
  let ours = try repository.recordFile(of: "steps")
  var taken: [String] = []
  for (step, pass) in try lastEnds(in: copy) where pass.passed {
    let record = "\(ours)/\(step)"
    let known = try ends(inRecord: record)
    let endsOne = known.indices.contains { at in
      pass.ends(known[at]) && !known[(at + 1)...].contains { $0.ends(known[at]) }
    }
    guard endsOne else { continue }
    try append(pass.line, to: record)
    taken.append(step)
  }
  return taken
}

func withoutEndingSlashes(_ path: String) -> String {
  var path = path[...]
  while path.hasSuffix("/") { path.removeLast() }
  return String(path)
}
