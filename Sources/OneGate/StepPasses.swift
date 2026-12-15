import Foundation

/// What each test step passed for: the ids git gives the paths it reads and the file it is written in, on this system
/// with this Swift. So a step runs once for the same files, on whatever branch or worktree of the clone, after another
/// step's failure too. In git's folder, as the trees' passes are, a file for each step.
final class StepPasses: ~Sendable {
  private let repository: Repository
  private let folder: String
  private let toolchain: String
  private let ids: [String: String]
  private var passed: [(file: String, paths: [String], entry: String)] = []

  init(of tree: String, in repository: Repository, on toolchain: String) throws {
    self.repository = repository
    self.toolchain = toolchain
    folder = try repository.recordFile(of: "steps")
    ids = try repository.ids(in: tree)
  }

  func holds(_ step: String, of part: String, reading paths: [String]) -> Bool {
    guard let entry = entry(for: paths, in: ids) else { return false }
    return (try? recordHolds("\(folder)/\(part)--\(step)", entry: entry)) ?? false
  }

  func note(_ step: String, of part: String, reading paths: [String]) {
    if let entry = entry(for: paths, in: ids) { passed.append(("\(part)--\(step)", paths, entry)) }
  }

  /// Records the passes noted, but of a step whose files changed while the gate ran.
  func record() throws {
    if passed.isEmpty { return }
    let (tree, untrusted) = try repository.writeTree()
    if untrusted != nil { return }
    let now = try repository.ids(in: tree)
    for (file, paths, entry) in passed where self.entry(for: paths, in: now) == entry {
      let path = "\(folder)/\(file)"
      if try recordHolds(path, entry: entry) { continue }
      let handle = try FileHandle(forWritingTo: try createIfMissing(path))
      defer { try? handle.close() }
      try handle.seekToEnd()
      try handle.write(contentsOf: Data("\(entry)\n".utf8))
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
