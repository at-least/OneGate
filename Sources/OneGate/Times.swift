import Foundation
import Synchronization

/// How long one run of every step took: what a later run is compared with, and what says which step or test to make
/// faster first. It names no machine but by its kind, as a note of it is public where the repository is.
struct RunTimes: Codable, Equatable {
  struct Step: Codable, Equatable {
    let name: String
    let seconds: Int64
    let passed: Bool
  }
  struct Test: Codable, Equatable {
    let name: String
    let seconds: Double
  }

  let began: Date
  /// HEAD, nil when the files were not all as it has them.
  let commit: String?
  /// `Linux, Swift 6.4.3`.
  let on: String
  /// `GitHub's, 4 cores`: the times of one kind say nothing of another's.
  let machine: String
  let passed: Bool
  var seconds: Int64
  var steps: [Step]
  let slowestTests: [Test]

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

  func keep(in repository: Repository) throws {
    let handle = try FileHandle(forWritingTo: try createIfMissing(try Self.file(in: repository)))
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("\(try line())\n".utf8))
  }
}

/// What the names of the times that are no part's begin with.
let ofTheGateItself = "gate/"

/// How many of a run's tests its times name.
private let slowestKept = 20

/// Takes the times of the run that is under way on this thread; none is, but in a run of every step.
final class RunTimer: Sendable {
  @TaskLocal static var current: RunTimer?

  private struct Taken {
    var steps: [RunTimes.Step] = []
    var tests: [String: Double] = [:]
  }

  private let began = Date()
  private let clock = ContinuousClock.now
  private let taken = Mutex(Taken())

  func step(_ name: String, since began: ContinuousClock.Instant, passed: Bool) {
    let step = RunTimes.Step(name: name, seconds: seconds(since: began), passed: passed)
    taken.withLock { $0.steps.append(step) }
  }

  /// The tests that swift test or xcodebuild says ended in `output`, each with its own seconds.
  func tests(in output: String) {
    for line in output.split(separator: "\n") {
      guard let (name, time) = testTime(line) else { continue }
      taken.withLock { $0.tests[name] = max($0.tests[name] ?? 0, time) }
    }
  }

  /// Nil when no step ran, as where every one had passed for these files already: such a run has no times.
  func times(commit: String?, on toolchain: String, passed: Bool) -> RunTimes? {
    let taken = taken.withLock { $0 }
    if taken.steps.allSatisfy({ $0.name.hasPrefix(ofTheGateItself) }) { return nil }
    let slowest = taken.tests.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
      .prefix(slowestKept)
    let github = environmentOfTheGate["GITHUB_ACTIONS"] == "true"
    return RunTimes(
      began: began, commit: commit, on: toolchain,
      machine: "\(github ? "GitHub's" : "own"), \(ProcessInfo.processInfo.processorCount) cores",
      passed: passed, seconds: seconds(since: clock), steps: taken.steps,
      slowestTests: slowest.map { RunTimes.Test(name: $0.key, seconds: $0.value) })
  }
}

/// The name and the seconds of the test a line ends; nil of one that was skipped, which took none.
func testTime(_ line: Substring) -> (name: String, seconds: Double)? {
  guard line.contains(" seconds"), case .ended(let name, let seconds) = testLine(line) else {
    return nil
  }
  return (name, seconds)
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
  let refusal = try pushed(commit, to: ref, in: repository) { noted in
    let lines = (noted ?? "").split(separator: "\n").map(String.init)
    return lines.contains(line) ? nil : (lines + [line]).joined(separator: "\n")
  }
  say(
    refusal.map {
      .failed(
        "gate: its times are in this clone alone, which changes nothing of how it ended: \($0)")
    }
      ?? .passed(
        "gate: its times are noted on \(commit.prefix(12)), \(ref): gate times compares them"))
}

/// Says how long the last runs of every step took, by origin's notes and this clone's own runs: for each system and kind
/// of machine the runs, then the newest one's steps beside what they took before, and its slowest tests.
func sayTimes(on systems: [GateSystem], in repository: Repository, say: (Line) -> Void) throws {
  do {
    try repository.fetchNotes(timesFolder)
  } catch {
    try refuseIfInterrupted()
    say(
      .failed("gate: origin's times are as last fetched, as they cannot be fetched now: \(error)"))
  }
  var runs: [RunTimes] = []
  for system in systems {
    for text in try repository.notes(in: timesRef(of: system)) { runs += RunTimes.read(text) }
  }
  let own = try RunTimes.file(in: repository)
  for run in RunTimes.read((try? String(contentsOfFile: own, encoding: .utf8)) ?? "")
  where !runs.contains(run) { runs.append(run) }
  if runs.isEmpty {
    say(.passed("gate: no run of every step has its times noted: gate test --all keeps them"))
    return
  }
  let kinds = Dictionary(grouping: runs) { run in
    "\(run.on.prefix { $0 != "," }), \(run.machine)"
  }
  for (kind, runs) in kinds.sorted(by: { $0.key < $1.key }) {
    for line in timesSaid(of: runs, on: kind) { say(.passed(line)) }
  }
}

/// How many runs of a kind of machine `gate times` lists, and how many before the newest its steps are compared with.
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
  lines.append(
    "  the newest one's steps, the longest first, with the middle of those before that passed")
  for step in newest.steps.sorted(by: { ($1.seconds, $0.name) < ($0.seconds, $1.name) }) {
    let before = last.dropLast().flatMap(\.steps).filter { $0.name == step.name && $0.passed }
      .map(\.seconds).sorted()
    let middle = before.isEmpty ? "none before" : "\(before[before.count / 2]) s before"
    lines.append(
      "    \(step.seconds) s, \(middle): \(step.name)\(step.passed ? "" : ", which failed")")
  }
  if newest.slowestTests.isEmpty { return lines }
  lines.append("  its slowest tests, each with what it waited for the others that ran beside it")
  for test in newest.slowestTests {
    lines.append("    \((test.seconds * 10).rounded() / 10) s: \(test.name)")
  }
  return lines
}
