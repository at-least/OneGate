import Foundation

extension RunTimes {
  /// The file of this clone that holds a line for each run, the newest last.
  static func file(in repository: Repository) throws -> String {
    try repository.recordFile(of: "times")
  }

  func line() throws -> String {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(self), as: UTF8.self)
  }

  /// Those of a file's or a note's lines; one that a later OneGate wrote in another shape is left out.
  static func read(_ text: String) -> [RunTimes] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return text.split(separator: "\n").compactMap {
      try? decoder.decode(RunTimes.self, from: Data($0.utf8))
    }
  }

  /// Adds it to `file`, a clone's (`file(in:)`).
  func keep(in file: String) throws {
    try append(try line(), to: file)
  }
}

func timesRef(of system: GateSystem) -> String { "\(timesFolder)\(system.rawValue.lowercased())" }

let timesFolder = "refs/notes/gate-times/"

/// Adds the run's times to the note of its commit on origin. A run that passed passed, whatever becomes of its times.
func noteTimes(_ times: RunTimes, in repository: Repository, say: (Line) -> Void) throws {
  guard let commit = times.commit else {
    say(.passed("gate: its times are in this clone alone, as the files were not HEAD's"))
    return
  }
  let line = try times.line()
  let ref = timesRef(of: .current)
  let refusal = try pushed(line: line, to: ref, of: commit, in: repository, say: say)
  say(
    refusal.map {
      .failed(
        "gate: its times are in this clone alone, which changes nothing of how it ended: \($0)")
    }
      ?? .passed(
        "gate: its times are noted on \(commit.prefix(12)), \(ref): one-gate times compares them"))
}

/// Says how long the last runs of every step took, by origin's notes and this clone's own runs: for each system and kind
/// of machine the runs, then the newest one's steps beside what they took before, and its slowest tests.
func sayTimes(on systems: [GateSystem], in repository: Repository, say: (Line) -> Void) throws {
  do {
    try repository.fetchNotes([timesFolder])
  } catch {
    try refuseIfInterrupted()
    say(
      .failed("gate: origin's times are as last fetched, as they cannot be fetched now: \(error)"))
  }
  let runs = try runsThisCloneHolds(on: systems, in: repository)
  if runs.isEmpty {
    say(.passed("gate: no run of every step has its times noted: one-gate test --all keeps them"))
    return
  }
  let kinds = Dictionary(grouping: runs) { run in
    "\(run.on.prefix { $0 != "," }), \(run.machine)"
  }
  for (kind, runs) in kinds.sorted(by: { $0.key < $1.key }) {
    for line in timesSaid(of: runs, on: kind) { say(.passed(line)) }
  }
}

/// Origin's notes as last fetched, and this clone's own runs.
private func runsThisCloneHolds(
  on systems: [GateSystem], in repository: Repository
) throws -> [RunTimes] {
  var runs: [RunTimes] = []
  for system in systems {
    for text in try repository.notes(in: timesRef(of: system)) { runs += RunTimes.read(text) }
  }
  let own = try RunTimes.file(in: repository)
  for run in RunTimes.read((try? String(contentsOfFile: own, encoding: .utf8)) ?? "")
  where !runs.contains(run) { runs.append(run) }
  return runs
}

/// How long a run of every step takes on this system, untraced as each run is that keeps its times, for who is about to
/// wait for one. It fetches nothing.
func saidOfTheLastRunThatPassed(in repository: Repository) throws -> String {
  saidOfTheLastRunThatPassed(of: try runsThisCloneHolds(on: [.current], in: repository))
}

/// One that failed may have stopped before most of its steps, so its time tells nothing of the next.
func saidOfTheLastRunThatPassed(of runs: [RunTimes]) -> String {
  guard let last = runs.filter(\.passed).max(by: { $0.began < $1.began }) else {
    return
      "how long that takes is not known, as this clone holds the time of no run of them all that passed (one-gate times "
      + "fetches origin's)"
  }
  return "untraced, the last run of them all that passed took \(last.seconds) s, begun at "
    + "\(last.began.formatted(.iso8601)) (\(last.on); \(last.machine))"
}

/// How many runs of a kind of machine `one-gate times` lists, and how many before the newest its steps are compared with.
private let runsSaid = 10

func timesSaid(of runs: [RunTimes], on kind: String) -> [String] {
  let last = runs.sorted { $0.began < $1.began }.suffix(runsSaid + 1)
  guard let newest = last.last else { return [] }
  var lines = ["\(kind): the last \(last.count) runs of every step, the newest last"]
  for run in last {
    lines.append(
      "  \(run.began.formatted(.iso8601)) \(run.commit?.prefix(12) ?? "of no commit") "
        + "\(run.passed ? "passed" : "failed") after \(run.seconds) s, \(run.on)")
  }
  let earlier = last.dropLast().flatMap(\.steps).filter(\.passed)
  lines.append(
    "  the newest one's steps, the longest first, with the middle of those before that passed"
      + (earlier.contains(where: \.countsItsWaits)
        ? ", but of none that a OneGate kept which counted a step's wait for its turn in its time"
        : ""))
  for step in newest.steps.sorted(by: { ($1.seconds, $0.name) < ($0.seconds, $1.name) }) {
    let before = earlier.filter { $0.name == step.name && !$0.countsItsWaits }.map(\.seconds)
      .sorted()
    let middle = before.isEmpty ? "none before" : "\(before[before.count / 2]) s before"
    lines.append(
      "    \(step.seconds) s, \(middle): \(step.name)\(step.passed ? "" : ", which failed")"
        + (step.waits.map(saidOfWaits) ?? ", what it waited for its turn counted in, if it did"))
  }
  for step in newest.steps {
    guard let suites = step.suites else { continue }
    lines.append(
      "  the slowest suites of \(step.name), each with the time of its tests"
        + (suites.leftOut == 0 ? "" : ", \(suites.leftOut) faster ones left out"))
    lines += suites.slowest.map(timeSaid)
  }
  if newest.slowestTests.isEmpty { return lines }
  lines.append("  its slowest tests, each with what it waited for the others that ran beside it")
  return lines + newest.slowestTests.map(timeSaid)
}

private func timeSaid(_ test: RunTimes.Test) -> String {
  "    \((test.seconds * 10).rounded() / 10) s: \(test.name)"
}
