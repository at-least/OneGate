import Foundation

private let failedMark = "failed: "

/// How each test step ended, and for what: the ids git gives the paths it reads and the file it is written in, on this
/// system with this Swift. So a step that passed runs once for the same files, on whatever branch or worktree of the
/// clone, after another step's failure too, and one that failed runs until it passed. In git's folder, as the trees'
/// passes are, a file for each step in a folder for each part, a line for each end, the newest last.
final class StepPasses: ~Sendable {
  private let repository: Repository
  private let folder: String
  private let toolchain: String
  private let ids: [String: String]
  /// Nil when there is no commit yet.
  private lazy var idsOfHEAD = repository.tree(of: "HEAD").flatMap { try? repository.ids(in: $0) }
  private var ended: [(step: String, paths: [String], entry: String, passed: Bool)] = []

  init(of tree: String, in repository: Repository, on toolchain: String) throws {
    self.repository = repository
    self.toolchain = toolchain
    folder = try repository.recordFile(of: "steps")
    ids = try repository.ids(in: tree)
  }

  /// Whether the step passed when it last ran for the files it reads as they are, nil when it never did.
  func passed(_ step: String, of part: String, reading paths: [String]) -> Bool? {
    guard let entry = entry(for: paths, in: ids) else { return nil }
    return lastEnd("\(part)/\(step)", for: entry)
  }

  /// Whether the step failed when it last ran for the files it reads as the last commit holds them: what changed since
  /// may be its mend. Its newest end may be of another branch's files.
  func failedForTheLastCommit(_ step: String, of part: String, reading paths: [String]) -> Bool {
    guard let idsOfHEAD, let entry = entry(for: paths, in: idsOfHEAD) else { return false }
    return lastEnd("\(part)/\(step)", for: entry) == false
  }

  func note(_ step: String, of part: String, reading paths: [String], passed: Bool) {
    if let entry = entry(for: paths, in: ids) {
      ended.append(("\(part)/\(step)", paths, entry, passed))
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

  /// Records the ends noted, but of a step whose files changed while the gate ran.
  func record() throws {
    if ended.isEmpty { return }
    let (tree, untrusted) = try repository.writeTree()
    if untrusted != nil { return }
    let now = try repository.ids(in: tree)
    for (step, paths, entry, passed) in ended where self.entry(for: paths, in: now) == entry {
      let line = passed ? entry : failedMark + entry
      if lines(of: step).last == line { continue }
      try append(line, to: "\(folder)/\(step)")
      if passed { tellOfTheRecord("the step \(step)") }
    }
  }

  /// Nil when one of the paths is not in the tree.
  private func entry(for paths: [String], in ids: [String: String]) -> String? {
    var read: [String] = []
    for path in Set(paths.map(withoutEndingSlashes)).sorted() {
      guard let id = ids[path] else { return nil }
      read.append("\(path)=\(id)")
    }
    return "\(toolchain): \(read.joined(separator: " "))"
  }
}

func withoutEndingSlashes(_ path: String) -> String {
  var path = path[...]
  while path.hasSuffix("/") { path.removeLast() }
  return String(path)
}

/// The path from the repository's root of the file a step is written in, as its compiler had it; the gate's whole folder
/// when no file of the repository is there, as of a gate built in another place.
func placeOfAStep(writtenIn file: String, files: [String], root: String) -> String {
  guard let real = unsafe realpath(file, nil) else { return gateFolder }
  defer { unsafe free(real) }
  let path = unsafe String(cString: real)
  guard path.hasPrefix("\(root)/") else { return gateFolder }
  let inside = String(path.dropFirst(root.count + 1))
  return files.contains(inside) ? inside : gateFolder
}

/// In one write at the file's end, as another worktree's gate may write its own line at the same time.
private func append(_ line: String, to path: String) throws {
  try FileManager.default.createDirectory(
    at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
  let descriptor = unsafe open(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    throw Refused(unsafe "cannot open \(path): \(String(cString: strerror(errno)))")
  }
  defer { close(descriptor) }
  let bytes = Array("\(line)\n".utf8)
  guard unsafe write(descriptor, bytes, bytes.count) == bytes.count else {
    throw Refused(unsafe "cannot write \(path): \(String(cString: strerror(errno)))")
  }
}
