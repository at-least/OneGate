import Foundation

private let failedMark = "failed: "

/// How each test step ended, and for what: the ids git gives the paths it reads, and what `one-gate.json` says of it, on
/// this system with this Swift. So a step that passed runs once for the same files, on whatever branch or worktree of the
/// clone, after another step's failure too, and one that failed runs until it passed. In git's folder, as the trees'
/// passes are, a file for each step in a folder for each part, a line for each end, the newest last.
package final class StepPasses: ~Sendable {
  private let repository: Repository
  private let folder: String
  private let toolchain: String
  private let ids: [String: String]
  /// False in a second try, whose failures alone are recorded.
  private let isRecordingPasses: Bool
  /// What `idsOfHEAD` answered, nil while no step has asked.
  private var idsOfHEADRead: [String: String]??
  private var ended: [(step: String, paths: [String], says: String, entry: String, passed: Bool)] =
    []

  package init(
    of tree: String, in repository: Repository, on toolchain: String, recordingPasses: Bool = true
  ) throws {
    self.repository = repository
    isRecordingPasses = recordingPasses
    self.toolchain = toolchain
    folder = try repository.recordFile(of: "steps")
    ids = try repository.ids(in: tree)
  }

  /// Whether the step passed when it last ran for the files it reads as they are, nil when it never did.
  func passed(_ step: String, of part: String, reading paths: [String], saying says: String)
    -> Bool?
  {
    guard let entry = entry(for: paths, saying: says, in: ids) else { return nil }
    return lastEnd("\(part)/\(step)", for: entry)
  }

  /// Whether the step failed when it last ran for the files it reads as the last commit holds them: what changed since
  /// may be its mend. Its newest end may be of another branch's files.
  func failedForTheLastCommit(
    _ step: String, of part: String, reading paths: [String], saying says: String
  ) throws -> Bool {
    guard let ids = try idsOfHEAD(), let entry = entry(for: paths, saying: says, in: ids) else {
      return false
    }
    return lastEnd("\(part)/\(step)", for: entry) == false
  }

  /// Read once; nil when there is no commit yet.
  private func idsOfHEAD() throws -> [String: String]? {
    if let idsOfHEADRead { return idsOfHEADRead }
    let ids = try repository.tree(of: "HEAD").map(repository.ids(in:))
    idsOfHEADRead = .some(ids)
    return ids
  }

  func note(
    _ step: String, of part: String, reading paths: [String], saying says: String, passed: Bool
  ) {
    if !passed || isRecordingPasses, let entry = entry(for: paths, saying: says, in: ids) {
      ended.append(("\(part)/\(step)", paths, says, entry, passed))
    }
  }

  private func lines(of step: String) -> [String] {
    ((try? String(contentsOfFile: "\(folder)/\(step)", encoding: .utf8)) ?? "").split(
      separator: "\n"
    ).map(String.init)
  }

  private func lastEnd(_ step: String, for entry: String) -> Bool? {
    lines(of: step).last { $0 == entry || $0 == failedMark + entry }.map { $0 == entry }
  }

  /// Records the ends noted, but of a step whose files changed while the gate ran. Answers the look at the files it took
  /// for that, nil where no end was noted.
  package func record() throws -> LookAtTheFiles? {
    if ended.isEmpty { return nil }
    let look = try repository.writeTree()
    if look.untrustedBecause != nil { return look }
    let now = try repository.ids(in: look.id)
    for (step, paths, says, entry, passed) in ended
    where self.entry(for: paths, saying: says, in: now) == entry {
      let line = passed ? entry : failedMark + entry
      if lines(of: step).last == line { continue }
      try append(line, to: "\(folder)/\(step)")
      if passed { tellOfTheRecord("the step \(step)") }
    }
    return look
  }

  /// Nil when one of the paths is not in the tree. `says` is what `one-gate.json` says of the step, in one line.
  private func entry(for paths: [String], saying says: String, in ids: [String: String]) -> String?
  {
    var read: [String] = []
    for path in Set(paths.map(withoutEndingSlashes)).sorted() {
      guard let id = ids[path] else { return nil }
      read.append("\(path)=\(id)")
    }
    return "\(toolchain): \(read.joined(separator: " ")) by \(says)"
  }
}

func withoutEndingSlashes(_ path: String) -> String {
  var path = path[...]
  while path.hasSuffix("/") { path.removeLast() }
  return String(path)
}
