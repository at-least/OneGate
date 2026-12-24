import Foundation

/// How a step ended, as a line of its record says it: by which OneGate, for which system, Swift and counts, and for what,
/// the ids of what it reads and what `one-gate.json` says of it.
struct StepEnd: Equatable {
  let passed: Bool
  let version: String
  /// `Linux, Swift 6.4.3`.
  let on: String
  let counts: CountsWritten
  let what: String

  private static let marks = [(true, "passed by OneGate "), (false, "failed by OneGate ")]

  init(passed: Bool, version: String, on: String, counts: CountsWritten, what: String) {
    self.passed = passed
    self.version = version
    self.on = on
    self.counts = counts
    self.what = what
  }

  /// Nil of a line of a OneGate that kept no counts, whose pass serves nothing.
  init?(line: String) {
    guard let (passed, mark) = Self.marks.first(where: { line.hasPrefix($1) }) else { return nil }
    // what it passed for may hold a colon too, and is the rest
    let parts = line.dropFirst(mark.count).split(separator: ": ", maxSplits: 2)
    guard parts.count == 3, let from = parts[1].range(of: ", \(CountsWritten.beginning)"),
      let counts = CountsWritten(parts[1][from.lowerBound...].dropFirst(2))
    else { return nil }
    self.init(
      passed: passed, version: String(parts[0]), on: String(parts[1][..<from.lowerBound]),
      counts: counts, what: String(parts[2]))
  }

  var line: String {
    let mark = passed ? Self.marks[0].1 : Self.marks[1].1
    return "\(mark)\(version): \(on), \(counts): \(what)"
  }
}

/// How each test step ended, and for what: the ids git gives the paths it reads, and what `one-gate.json` says of it, on
/// this system with this Swift, by the counts of what every step and one of its kind goes through (`countsOfSteps`). So a
/// step that passed runs once for the same files, on whatever branch or worktree of the clone, after another step's
/// failure and under a later OneGate that holds it to the same too, and one that failed runs until it passed. In git's
/// folder, as the trees' passes are, a file for each step in a folder for each part, a line for each end, the newest last.
package final class StepPasses: ~Sendable {
  private let repository: Repository
  private let folder: String
  private let on: String
  private let version: String
  let counts: CountsOfSteps
  private let ids: [String: String]
  /// False in a second try, whose failures alone are recorded.
  private let isRecordingPasses: Bool
  /// What `idsOfHEAD` answered, nil while no step has asked.
  private var idsOfHEADRead: [String: String]??
  private var ended: [(step: String, paths: [String], says: String, end: StepEnd)] = []
  /// The kinds of which it was said that their steps run for a count that was raised.
  private var saidToBeRaised: Set<KindOfAStep> = []

  /// `on` is the system and the Swift, `Linux, Swift 6.4.3`.
  package init(
    of tree: String, in repository: Repository, on: String, recordingPasses: Bool = true,
    version: String = oneGateVersion, counts: CountsOfSteps = countsOfSteps
  ) throws {
    self.repository = repository
    isRecordingPasses = recordingPasses
    self.on = on
    self.version = version
    self.counts = counts
    folder = try repository.recordFile(of: "steps")
    ids = try repository.ids(in: tree)
  }

  /// How the step ended when it last ran for the files it reads as they are, by the counts of now; nil when it never did.
  func lastEnd(
    of step: String, of part: String, kind: KindOfAStep, reading paths: [String],
    saying says: String
  ) -> StepEnd? {
    guard let what = what(paths, saying: says, in: ids) else { return nil }
    return lastEnd("\(part)/\(step)", by: counts.written(of: kind), for: what)
  }

  /// Whether the step failed when it last ran for the files it reads as the last commit holds them: what changed since
  /// may be its mend. Its newest end may be of another branch's files.
  func failedForTheLastCommit(
    _ step: String, of part: String, kind: KindOfAStep, reading paths: [String],
    saying says: String
  ) throws -> Bool {
    guard let ids = try idsOfHEAD(), let what = what(paths, saying: says, in: ids) else {
      return false
    }
    return lastEnd("\(part)/\(step)", by: counts.written(of: kind), for: what)?.passed == false
  }

  /// Read once; nil when there is no commit yet.
  private func idsOfHEAD() throws -> [String: String]? {
    if let idsOfHEADRead { return idsOfHEADRead }
    let ids = try repository.tree(of: "HEAD").map(repository.ids(in:))
    idsOfHEADRead = .some(ids)
    return ids
  }

  /// Why a step that has no end by the counts of now runs, where it would be skipped by a pass of before had no count been
  /// raised since: by its own last end, or, with none kept, by `lastPass`, the newest commit every step passed for since
  /// which nothing it reads changed. Nil where it runs for another reason, and once it was said for a step of its kind.
  func whyAPassOfBeforeIsNone(
    _ step: String, of part: String, kind: KindOfAStep, reading paths: [String],
    saying says: String, lastPass: LastPass?
  ) -> String? {
    guard !saidToBeRaised.contains(kind), let what = what(paths, saying: says, in: ids) else {
      return nil
    }
    let own = ends(of: "\(part)/\(step)").last { $0.on == on && $0.what == what }
    // one that failed is to run whatever the counts are
    if own?.passed == false { return nil }
    guard
      let (counts, version) = own.map({ ($0.counts, $0.version) })
        ?? lastPass.map({ ($0.counts, $0.version) })
    else { return nil }
    let raised = self.counts.raised(since: counts, for: kind)
    if raised.isEmpty { return nil }
    saidToBeRaised.insert(kind)
    return
      "runs again, though nothing it reads changed since it passed by OneGate \(version), as "
      + raised.joined(separator: "; and ")
      + " (said once for the steps of \"\(kind.rawValue)\")"
  }

  func note(
    _ step: String, of part: String, kind: KindOfAStep, reading paths: [String],
    saying says: String, passed: Bool
  ) {
    if !passed || isRecordingPasses, let what = what(paths, saying: says, in: ids) {
      let end = StepEnd(
        passed: passed, version: version, on: on, counts: counts.written(of: kind), what: what)
      ended.append(("\(part)/\(step)", paths, says, end))
    }
  }

  private func ends(of step: String) -> [StepEnd] {
    ((try? String(contentsOfFile: "\(folder)/\(step)", encoding: .utf8)) ?? "").split(
      separator: "\n"
    ).compactMap { StepEnd(line: String($0)) }
  }

  private func lastEnd(_ step: String, by counts: CountsWritten, for what: String) -> StepEnd? {
    ends(of: step).last { $0.on == on && $0.counts == counts && $0.what == what }
  }

  /// Records the ends noted, but of a step whose files changed while the gate ran. Answers the look at the files it took
  /// for that, nil where no end was noted.
  package func record() throws -> LookAtTheFiles? {
    if ended.isEmpty { return nil }
    let look = try repository.writeTree()
    if look.untrustedBecause != nil { return look }
    let now = try repository.ids(in: look.id)
    for (step, paths, says, end) in ended where what(paths, saying: says, in: now) == end.what {
      if ends(of: step).last == end { continue }
      try append(end.line, to: "\(folder)/\(step)")
      if end.passed { tellOfTheRecord("the step \(step)") }
    }
    return look
  }

  /// Nil when one of the paths is not in the tree. `says` is what `one-gate.json` says of the step, in one line.
  private func what(_ paths: [String], saying says: String, in ids: [String: String]) -> String? {
    var read: [String] = []
    for path in Set(paths.map(withoutEndingSlashes)).sorted() {
      guard let id = ids[path] else { return nil }
      read.append("\(path)=\(id)")
    }
    return "\(read.joined(separator: " ")) by \(says)"
  }
}

func withoutEndingSlashes(_ path: String) -> String {
  var path = path[...]
  while path.hasSuffix("/") { path.removeLast() }
  return String(path)
}
