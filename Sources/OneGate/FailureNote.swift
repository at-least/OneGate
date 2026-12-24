import Foundation

/// The commits a whole gate failed on, by GitHub's run or by `one-gate test --all --note --unattended`: one note of a
/// commit for all systems, in the form `FailureNote` reads.
let failuresRef = "refs/notes/gate-failed"

/// The commits with a whole gate that ended as neither a pass nor surely a failure of theirs: its failed steps passed when
/// they ran once more, a pass of every step was recorded meanwhile, or the cause may be the machine's, the network's or
/// another repository's crash (`isOfTheCommit`). A ref for each system, a line for each such run.
let undecidedFolder = "refs/notes/gate-undecided/"

func undecidedRef(of system: GateSystem) -> String {
  undecidedFolder + system.rawValue.lowercased()
}

/// The note of a commit in `failuresRef`. What a system's gate printed or ended with stands under a line
/// `-- <system>` of its own. What stands before the first such line is GitHub's: its run's page, and what kept a gate from
/// its beginning; so a note with nothing there is of no run of GitHub's.
package struct FailureNote: Equatable {
  private(set) var ofGitHubsRun = ""
  private(set) var sections: [(system: GateSystem, text: String)] = []

  package static func == (one: Self, other: Self) -> Bool { one.text == other.text }

  package init(_ note: String) {
    var before: [Substring] = []
    var parts: [(system: GateSystem, lines: [Substring])] = []
    for line in note.split(separator: "\n", omittingEmptySubsequences: false) {
      if let system = GateSystem.allCases.first(where: { line == Self.heading(of: $0) }) {
        parts.append((system, []))
      } else if parts.isEmpty {
        before.append(line)
      } else {
        parts[parts.count - 1].lines.append(line)
      }
    }
    ofGitHubsRun = before.joined(separator: "\n")
    sections = parts.map { ($0.system, $0.lines.joined(separator: "\n")) }
  }

  private static func heading(of system: GateSystem) -> String { "-- \(system.rawValue)" }

  var text: String {
    let parts = sections.flatMap { [Self.heading(of: $0.system), $0.text] }
    return ((ofGitHubsRun.isEmpty ? [] : [ofGitHubsRun]) + parts).joined(separator: "\n")
  }

  /// How a section begins that a machine of one's own wrote (`noteFailure`), which GitHub's run writes none of.
  static let ofAMachine = ofAMachine(by: "one-gate")
  /// The same by the former program: a commit of before its repository moved keeps the note it was given.
  static let ofAMachineByTheFormerProgram = ofAMachine(by: formerProgram)

  private static func ofAMachine(by program: String) -> String {
    "\(program) test --all --note \(Run.unattended), OneGate "
  }

  private static func isOfAMachine(_ text: String) -> Bool {
    text.hasPrefix(ofAMachine) || text.hasPrefix(ofAMachineByTheFormerProgram)
  }

  /// The note as GitHub's run left it, whole but for the sections a machine of one's own wrote; nil where no run of
  /// GitHub's noted a failure.
  package var ofGitHub: String? {
    if ofGitHubsRun.isEmpty { return nil }
    var kept = self
    kept.sections.removeAll { Self.isOfAMachine($0.text) }
    return kept.text
  }

  /// What failed on a system, nil where the note tells no failure of its gate.
  func whatFailed(on system: GateSystem) -> String? {
    let ends = sections.filter { $0.system == system }.map(\.text)
    return ends.isEmpty ? nil : whatFailedOnCI(ends.joined(separator: "\n"))
  }

  /// Whether a run of GitHub's noted what failed on a system, and no machine of one's own.
  func isOfGitHub(on system: GateSystem) -> Bool {
    !ofGitHubsRun.isEmpty
      && sections.contains { $0.system == system && !Self.isOfAMachine($0.text) }
  }

  /// The note with a system's section in place of the one it had, the others' as they were, this one last.
  func with(_ text: String, of system: GateSystem) -> FailureNote {
    var changed = self
    changed.sections.removeAll { $0.system == system }
    changed.sections.append((system, text))
    return changed
  }
}

/// The steps the gate's last lines name, or where it came to none, the last line printed, so that two failures of no
/// step are not taken for one.
package func whatFailedOnCI(_ note: String) -> String {
  let lines = note.split(separator: "\n").map(String.init)
  let ends = lines.filter { $0.hasPrefix("gate: failed at ") || $0.hasPrefix("gate: stopped at ") }
    .map { String($0.dropFirst("gate: ".count)) }
  if ends.isEmpty {
    let last = cutWithoutKeys(note, to: .lastLines(1)).text
    return "\(noStepNamed), its last line: \(last.isEmpty ? "none" : last)"
  }
  return Set(ends).sorted().joined(separator: "; ")
}

/// How a run ended that did not pass, as others read it. A note of a public repository is public, and what a gate prints
/// on a machine of one's own may name its folders and private repositories: so the look that refused it or what its steps
/// did, by OneGate's words for it, or the steps the gate names, which `one-gate.json` names too, and how the run ended, and
/// nothing more of what it printed. Where it stopped is the gate's own word (`WhereAGateStopped`), as a line of what it
/// printed may be a step's that reads like one of its last.
private func published(_ failure: Failure) -> String {
  guard let status = failure.run.ownStatus else { return failure.told }
  if case .look(let look) = failure.stopped {
    return "stopped at \(look.rawValue), before its first part, with exit status \(status)"
  }
  if case .afterItsLastPart(let why) = failure.stopped {
    return "\(why.said), with exit status \(status)"
  }
  return failure.stopped.steps.map {
    failure.stopped.isOfAnothersCrash
      ? "\($0), as another repository's test program crashed while its UI tests ran" : $0
  }
    ?? "stopped at \(noStepNamed), with exit status \(status), and why is in the run's output alone, on the machine that "
    + "ran it"
}

/// Whether a run that failed is the commit's failure, by where each of its tries stopped: at each the gate ended by
/// itself, at a check, a step or a look that is the commit's (`mayStopForTheMachine`), or after its last part for what its
/// steps did (`StopAfterTheParts`). A try that a signal, its bound or a program's end by a signal ended, or that stopped
/// nowhere it names, as in vain for free memory or by an error of OneGate's own, a record it could not write among them,
/// says nothing sure of the commit; nor does one whose steps failed for the crash of another repository's test program
/// alone, whatever the other try came to, as the commit is run again then.
func isOfTheCommit(_ failures: [Failure]) -> Bool {
  failures.allSatisfy { failure in
    guard failure.run.ownStatus != nil else { return false }
    return switch failure.stopped {
    case .parts: !failure.stopped.isOfAnothersCrash
    case .afterItsLastPart: true
    case .look(let look): !look.mayStopForTheMachine
    case .atARecordedPass, .onceItsPassWasRecorded, .nowhereItNames: false
    }
  }
}

/// Notes on `commit` that its whole gate failed on this system, in place of what this system's note said before.
/// Answers why origin has no such note, nil once it has.
func noteFailure(
  _ failures: [Failure], of commit: String, in repository: Repository, say: (Line) -> Void
) throws -> String? {
  var lines = [
    "\(FailureNote.ofAMachine)\(oneGateVersion), ended \(Date().formatted(.iso8601))"
  ]
  for line in failures.map({ "gate: \(published($0))" }) where !lines.contains(line) {
    lines.append(line)
  }
  let section = lines.joined(separator: "\n")
  return try pushed(commit, to: failuresRef, in: repository, say: say) { noted in
    let wanted = FailureNote(noted ?? "").with(section, of: .current).text
    return noted == wanted ? nil : wanted
  }
}

/// Notes on `commit` a run on this system that decided nothing of it and ended at `time`; answers as `noteFailure`.
func noteUndecided(
  _ run: WholeRun, of commit: String, in repository: Repository, at time: Date,
  say: (Line) -> Void
) throws -> String? {
  var ends: [String] = []
  for end in run.failures.map(published) where !ends.contains(end) { ends.append(end) }
  switch run.end {
  case .passedAtTheSecondRun: ends.append("passed when it ran once more")
  case .foundAPass: ends.append(run.failures[0].whosePass)
  case .passed, .notForThisSystem, .failed: break
  }
  // to the thousandth, as a line that is there already is added once: of two runs that end in one second each counts
  let ended = time.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
  return try pushed(
    line: "\(ended) \(ends.joined(separator: "; then "))",
    to: undecidedRef(of: .current), of: commit, in: repository, say: say)
}

/// What the lines of a commit's note in `undecidedRef` say, each without its time.
func undecidedEnds(in note: String?) -> [String] {
  (note ?? "").split(separator: "\n").map { line in
    line.split(separator: " ", maxSplits: 1).last.map(String.init) ?? ""
  }
}
