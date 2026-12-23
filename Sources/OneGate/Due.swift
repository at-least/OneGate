import Foundation

/// How many runs of a commit may end undecided (`undecidedRef`) before `one-gate due` leaves it: each is told by its exit
/// status, one run more may give the commit its pass where the cause was the machine's or the network's, and a commit is
/// not run each night for ever.
let undecidedAtMost = 2

/// The exit status of `one-gate due` where a clone could not be looked at: what it printed holds of the others.
let notEachLookedAt: Int32 = 75

/// One thing that is due, as `one-gate due` prints it: a run, by `system` and `run`, or what is to be told of runs that
/// ended: a failure, on GitHub's machines or on one's own, a commit whose runs on one's own decided nothing, or that
/// GitHub ended none. A run of the whole gate says the last pass beside it. The README's table says each key.
struct Due: Encodable, Equatable {
  let repository: String
  let origin: String
  let commit: String
  var system: String?
  var run: String?
  var failedOnGitHub: String?
  var noEndOnGitHub: String?
  var failedOnOwnMachine: String?
  var undecidedOnOwnMachine: String?
  var lastPassed: String?
  var lastPassedAt: String?

  /// `lastPassed` where no commit of main has a pass: it is said, as a key left out could mean something else.
  static let noPass = "none"
  static let wholeGate = "one-gate test --all --note \(Run.unattended)"
  static let reads = "one-gate reads --note"

  func line() throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(self), as: UTF8.self)
  }
}

/// `one-gate due --each <folder> [--repository <folder>]…`: what is due of each clone, a line of JSON for each thing, and
/// to the errors one line for each clone that says what is due and what is left out and why. It runs nothing and keeps
/// nothing: what it knows is origin's main and origin's notes, so any machine answers the same.
func sayWhatIsDue(
  _ words: [String], from folder: String, now: Date = Date(), say: (Line) -> Void
) throws -> Int32 {
  guard words.first == eachClone else {
    throw Refused(
      "one-gate due takes \(eachClone) and the folder of the clones to look at: \(usage(of: "due"))"
    )
  }
  let clones = try clones(
    named: Array(words.dropFirst()), from: folder, command: "one-gate due",
    where: { isClone($0) || isBareClone($0) })
  let names = clones.map(nameOfClone)
  if let twice = names.first(where: { name in names.count { $0 == name } > 1 }) {
    throw Refused(
      "\(clones.filter { nameOfClone($0) == twice }.joined(separator: " and ")) are both named \(twice), by which what "
        + "is due is told: keep one of them in the folder")
  }
  var notLookedAt: [String] = []
  for (clone, name) in zip(clones, names) {
    do {
      let look = try lookForWhatIsDue(in: clone, named: name, at: now)
      // written before the next clone is looked at, as a look may end at any
      for due in look.due { say(.passed(try due.line())) }
      if let refused = look.refused { throw refused }
      say(.failed("one-gate due: \(name): \(look.said.joined(separator: "; "))"))
    } catch {
      try refuseIfInterrupted()
      notLookedAt.append(name)
      let why = "\(error)".split(whereSeparator: \.isNewline).joined(separator: " ")
      say(.failed("one-gate due: \(name): could not be looked at: \(why)"))
    }
  }
  guard notLookedAt.isEmpty else {
    say(
      .failed(
        "one-gate due: \(notLookedAt.joined(separator: " ")) could not be looked at, as said above, so what is due of it "
          + "beside the lines printed is not known (exit status \(notEachLookedAt))"))
    return notEachLookedAt
  }
  return 0
}

private struct LookForDue {
  var due: [Due] = []
  /// What is due and what is left out and why, in the words of the clone's one line.
  var said: [String] = []
  /// Why its description does not read, which leaves what is due of its runs unknown and `due` as it is.
  var refused: (any Error)?
}

private func lookForWhatIsDue(in clone: String, named name: String, at now: Date) throws
  -> LookForDue
{
  try refuseUnlessItsOwnRepository(clone)
  guard let origin = try configuredOrigin(of: clone) else {
    throw Refused("it has no origin: git remote add origin <address>, or delete the clone")
  }
  let tip = try fetchedMain(in: clone, to: .ofDue)
  var look = LookForDue(said: ["main is at \(tip.prefix(12))"])
  func file(_ path: String, of commit: String = tip) throws -> String? {
    // asked first, as one that cannot be read is an error and no file the commit lacks
    if try answer(git(["ls-tree", "--name-only", commit, "--", path]), in: clone).isEmpty {
      return nil
    }
    return try answer(git(["show", "\(commit):\(path)"]), in: clone)
  }
  func files(of commit: String) throws -> [String] {
    try answer(git(["ls-tree", "-r", "-z", "--name-only", commit]), in: clone)
      .split(separator: "\0").map(String.init)
  }
  switch try whyLeftOutForTheFormerDescription(where: { try file($0) != nil }) {
  case .holdsBoth?:
    // the former program leaves it out too, so with a status of 0 nobody would hear that no gate of it runs
    throw Refused("\(LeftOutForTheFormerDescription.holdsBoth)")
  case .hasNotMoved?:
    look.said.append("left out, as \(LeftOutForTheFormerDescription.hasNotMoved)")
    return look
  case nil: break
  }
  let described = try file(descriptionFile)
  var notes = try MainsNotes(fetchedInto: clone, to: .ofDue, refused: { throw $0 })
  func due(of commit: String = tip) -> Due {
    Due(repository: name, origin: origin, commit: commit)
  }

  // before the description is read, as GitHub's run of a commit with none, or with one that is refused, fails there and
  // is to be told
  let onGitHub = try file(gateWorkflow).map(systemsOfTheGateCall) ?? []
  if !onGitHub.isEmpty {
    let ends = try notes.onGitHub(running: onGitHub, tip: tip)
    if case .failed(let commit)? = ends.ended {
      var failed = due(of: commit)
      failed.failedOnGitHub = whatFailedOnCI(ends.noteOfTheFailure(commit))
      look.due.append(failed)
      look.said.append("\(commit.prefix(12)) failed on GitHub's machines")
    }
    if let since = try unendedOnGitHub(ends, in: clone) {
      let isLate = now.timeIntervalSince(since) >= longestWaitForCI
      look.said.append(
        "GitHub has ended no run since \(since.formatted(.iso8601))"
          + (isLate ? "" : ", which is no longer than one may take"))
      if isLate {
        var unended = due()
        unended.noEndOnGitHub = since.formatted(.iso8601)
        look.due.append(unended)
      }
    }
  }

  guard let described else {
    look.said.append("left out, as main has no \(descriptionFile)")
    return look
  }
  let filesOfTheTip = try files(of: tip)
  let systems: [GateSystem]
  do {
    systems = try description(reading: Data(described.utf8), files: filesOfTheTip).systems
  } catch {
    look.refused = error
    return look
  }

  for system in GateSystem.allCases where systems.contains(system) {
    let gate = "the whole gate on \(system.rawValue)"
    if onGitHub.contains(system) {
      look.said.append("\(gate) is left out, as GitHub runs it by \(gateWorkflow)")
      continue
    }
    let ends = try notes.onOwnMachines(running: system, tip: tip)
    if let failed = ends.failed, failed.isOfGitHub {
      look.said.append(
        "\(failed.commit.prefix(12)) failed on \(system.rawValue) on GitHub's machines, which run it no more, so no line "
          + "tells it")
    } else if let failed = ends.failed {
      var told = due(of: failed.commit)
      (told.system, told.failedOnOwnMachine) = (system.rawValue, failed.what)
      look.due.append(told)
      look.said.append("\(failed.commit.prefix(12)) failed on \(system.rawValue)")
    }
    if let undecided = ends.leftUndecided {
      var told = due(of: undecided.commit)
      (told.system, told.undecidedOnOwnMachine) = (system.rawValue, undecided.last)
      look.due.append(told)
      look.said.append(
        "\(undecided.runs) runs of \(undecided.commit.prefix(12)) on \(system.rawValue) decided nothing"
      )
    }
    if try notes.note(of: tip, in: noteRef(of: system)) != nil {
      look.said.append("\(gate) is left out, as it passed")
      continue
    }
    if let failed = ends.failed, failed.commit == tip {
      look.said.append(
        "\(gate) is left out until main moves or it is run by hand, as it failed: \(failed.what)")
      continue
    }
    if let undecided = ends.leftUndecided, undecided.commit == tip {
      look.said.append(
        "\(gate) is left out until main moves or it is run by hand, as \(undecided.runs) runs decided nothing, the last "
          + "so: \(undecided.last)")
      continue
    }
    var run = due()
    (run.system, run.run) = (system.rawValue, Due.wholeGate)
    run.lastPassed = ends.lastPassed ?? Due.noPass
    run.lastPassedAt = try ends.lastPassed.map {
      try notes.timeOfTheNote(of: $0, in: noteRef(of: system)).formatted(.iso8601)
    }
    look.due.append(run)
    look.said.append("\(gate) is due")
  }

  /// Why the reads of a commit before the tip are not to be looked at, nil where they are: `one-gate reads` is run there.
  func whyNoLookAtTheReads(of commit: String) throws -> String? {
    if commit == tip { return nil }
    guard let described = try file(descriptionFile, of: commit) else {
      return "it has no \(descriptionFile)"
    }
    let files = try files(of: commit)
    do {
      let itsSystems = try description(reading: Data(described.utf8), files: files).systems
      return itsSystems.contains(.linux) ? nil : "its \(descriptionFile) does not name Linux"
    } catch {
      let why = "\(error)".split(whereSeparator: \.isNewline).joined(separator: " ")
      return "this OneGate does not read its \(descriptionFile): \(why)"
    }
  }

  // strace is Linux's. Main may have a new tip at each look, none of which passed yet, so it is due of the newest that did
  if systems.contains(.linux) {
    if let passed = try notes.newestPassed(on: .linux, tip: tip) {
      let ofIt =
        passed == tip
        ? "" : " of \(passed.prefix(12)), the newest commit of main that passed on Linux,"
      if let why = try whyNoLookAtTheReads(of: passed) {
        look.said.append("one-gate reads\(ofIt) is left out, as \(why)")
      } else if readsAreDue(
        after: try notes.lastLookAtTheReads(before: tip),
        gate: try answer(git(["rev-parse", "\(passed):\(descriptionFile)"]), in: clone), at: now)
      {
        var reads = due(of: passed)
        (reads.system, reads.run) = (GateSystem.linux.rawValue, Due.reads)
        look.due.append(reads)
        look.said.append("one-gate reads\(ofIt) is due")
      } else {
        look.said.append("one-gate reads\(ofIt) is left out, as its last look still holds")
      }
    } else {
      look.said.append("one-gate reads is left out, as no commit of main passed on Linux")
    }
  } else {
    look.said.append("one-gate reads is left out, as main's \(descriptionFile) does not name Linux")
  }
  return look
}

/// git looks for a repository in the folders above one it cannot read, and would answer for that one.
private func refuseUnlessItsOwnRepository(_ clone: String) throws {
  func whole(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
  }
  let found = try answer(git(["rev-parse", "--absolute-git-dir"]), in: clone)
  guard [whole(clone), whole("\(clone)/.git")].contains(whole(found)) else {
    throw Refused(
      "git cannot read \(clone), and answers for \(found) above it: clone the repository again")
  }
}

/// Since when GitHub ended no run of main, though it moved on; nil where its tip has an end. No git repository says when a
/// commit was pushed, so it is the time of the oldest commit after the newest with an end; where none has one, of the
/// oldest that has the workflow, as those before it are run by nobody.
private func unendedOnGitHub(_ ends: OnGitHub, in clone: String) throws -> Date? {
  var waiting = ends.commits
  if let ended = ends.ended?.commit {
    waiting = Array(waiting.prefix { $0 != ended })
  } else if let tip = waiting.first {
    let added = try answer(
      git([
        "log", "--first-parent", "-m", "-n", "1", "--diff-filter=A", "--format=%H", tip, "--",
        gateWorkflow,
      ]), in: clone)
    if let at = waiting.firstIndex(of: added) { waiting = Array(waiting[...at]) }
  }
  guard let oldest = waiting.last else { return nil }
  let seconds = try answer(git(["show", "--no-patch", "--format=%ct", oldest]), in: clone)
  guard let time = TimeInterval(seconds) else {
    throw Refused("git gives no time of the commit \(oldest): \(seconds)")
  }
  return Date(timeIntervalSince1970: time)
}
