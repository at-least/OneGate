import Foundation

// What a run is given of the repository: the tree of its files, the record of the trees that passed, and the paths
// changed since main.

/// How much of the gate a run is.
public enum Run: Sendable {
  /// Every check and every test step, unless the tree of the files already passed them on this system: a pass is
  /// recorded for the tree.
  case whole
  /// Every check, and the test steps that read a path changed since the branch left main, uncommitted and untracked
  /// files counted. `gate` is the gate's own folder: a change in it runs every step. A quick pass is no gate and
  /// records nothing, as a step that names too few paths is skipped unseen.
  case quick(gate: String)
}

/// This system's name in the record: a pass on one says nothing of the other, whose parts differ.
private var system: String {
  #if os(macOS)
    "macOS"
  #else
    "Linux"
  #endif
}

/// The repository that holds `folder`: its files' tree, its record, and what changed since main.
struct Repository {
  /// The folder of its root: every path a step reads is relative to it.
  let root: String

  init(holding folder: String) throws {
    root = try answer(git(["rev-parse", "--show-toplevel"]), in: folder)
  }

  /// The tree of the files as they are, untracked ones that git does not ignore with them: the tree a commit of them
  /// all would have, read through an index of its own so that the repository's stays as it is.
  func tree() throws -> String {
    try inFolder { scratch in
      let index = "\(scratch)/index"
      let own = try read(["rev-parse", "--path-format=absolute", "--git-path", "index"])
      // a copy keeps what git knows of each file's times, so files that did not change are not read again
      if FileManager.default.fileExists(atPath: own) {
        try FileManager.default.copyItem(atPath: own, toPath: index)
      }
      try run(git(["add", "--all"], index: index), in: root)
      return try answer(git(["write-tree"], index: index), in: root)
    }
  }

  /// Why the tree may not be the files as they are, or nil: a submodule's tree holds only its commit, and git reads
  /// no file it is told to take as unchanged.
  func treeUntrustedBecause() throws -> String? {
    let entries = paths(try read(["ls-files", "--stage", "-z"]))
    if let submodule = entries.first(where: { $0.hasPrefix("160000 ") }) {
      return
        "it has a submodule, whose files no tree holds: \(submodule.split(separator: "\t").last ?? "")"
    }
    let tagged = paths(try read(["ls-files", "-v", "-z"]))
    if let unread = tagged.first(where: { $0.first.map { $0.isLowercase || $0 == "S" } == true }) {
      return
        "git is told to take \(unread.dropFirst(2)) as unchanged (assume-unchanged or skip-worktree)"
    }
    return nil
  }

  /// The file that records the passes of `tree`: in git's own folder, which every worktree of this clone shares and
  /// no commit holds.
  func record(of tree: String) throws -> String {
    let common = try read(["rev-parse", "--path-format=absolute", "--git-common-dir"])
    return "\(common)/gate-records/\(tree)"
  }

  /// The files that differ between two trees.
  func changed(from tree: String, to other: String) throws -> [String] {
    paths(try read(["diff-tree", "-r", "--name-only", "-z", "--no-renames", tree, other]))
  }

  /// The files git knows or would add: every path a step may read is one of them or a folder of them.
  func files() throws -> [String] {
    paths(try read(["ls-files", "--cached", "--others", "--exclude-standard", "-z"]))
  }

  /// The files changed since the branch left main: committed, staged, unstaged and untracked. A moved file counts in
  /// its old place and its new.
  func changedSinceMain() throws -> [String] {
    let base: String
    do {
      base = try read(["merge-base", "main", "HEAD"])
    } catch {
      throw Refused(
        "a quick run takes the files changed since the branch left main, and \(root) has no main it shares a commit "
          + "with: run the whole gate")
    }
    return paths(try read(["diff", "--name-only", "-z", "--no-renames", base]))
      + paths(try read(["ls-files", "--others", "--exclude-standard", "-z"]))
  }

  private func read(_ words: [String]) throws -> String {
    try answer(git(words), in: root)
  }

  private func paths(_ output: String) -> [String] {
    output.split(separator: "\0").map(String.init)
  }
}

/// `git` with `words`, the repository found from the folder it runs in: a hook's GIT_DIR and its like would name
/// another, and a subfolder for the root. `index` is the index file it reads instead of the repository's.
private func git(_ words: [String], index: String? = nil) -> [String] {
  let unset = [
    "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY",
  ]
  return ["env"] + unset.flatMap { ["-u", $0] } + (index.map { ["GIT_INDEX_FILE=\($0)"] } ?? [])
    + ["git"] + words
}

/// Runs the gate on the repository that holds `repository`, as `run` says, and answers this process's exit status: 0
/// when every part passed, or the tree already had. Each part's name is one word, as the record and the last line
/// list them.
public func runGate(
  _ parts: [Part], repository: String, run: Run, say: @escaping (Line) -> Void
) -> Int32 {
  do {
    if let spaced = parts.first(where: { $0.name.contains { $0.isWhitespace || $0 == "/" } }) {
      throw Refused(
        "the part name \"\(spaced.name)\" holds a space or a slash: name each part with one word, as the record "
          + "and the gate's last line list them")
    }
    let repository = try Repository(holding: repository)
    switch run {
    case .whole: return try runWhole(parts, repository, say: say)
    case .quick(let gate): return try runQuickly(parts, repository, gate: gate, say: say)
    }
  } catch {
    exitIfInterrupted()
    say(.failed("gate: \(error)"))
    return 1
  }
}

private func runWhole(_ parts: [Part], _ repository: Repository, say: @escaping (Line) -> Void)
  throws -> Int32
{
  let names = parts.map(\.name).joined(separator: " ")
  let entry = "\(system): \(names)"
  let tree = try repository.tree()
  let record = try repository.record(of: tree)
  let untrusted = try repository.treeUntrustedBecause()
  if let untrusted {
    say(.passed("gate: no record is read or written, as \(untrusted)"))
  } else if FileManager.default.fileExists(atPath: record),
    try String(contentsOfFile: record, encoding: .utf8).split(separator: "\n").contains(
      Substring(entry))
  {
    say(
      .passed(
        "gate: \(names) already passed on \(system) for the tree \(tree), so nothing ran: delete \(record) to run "
          + "them again"))
    return 0
  }
  let ran = runParts(parts, changed: nil, files: try repository.files(), say: say)
  guard ran.ends.isEmpty else {
    say(.failed("gate: \(ran.ends.joined(separator: "; "))"))
    return 1
  }
  say(.passed("gate: every part passed: \(names)"))
  guard untrusted == nil else { return 0 }
  do {
    let now = try repository.tree()
    guard now == tree else {
      let files = try repository.changed(from: tree, to: now)
      say(
        .passed(
          "gate: the pass is recorded for no tree, as files changed while it ran: "
            + files.joined(separator: " ")))
      return 0
    }
    let handle = try FileHandle(forWritingTo: try fileToAppend(record))
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data((entry + "\n").utf8))
  } catch {
    say(.passed("gate: the pass is recorded for no tree, as recording it failed: \(error)"))
    return 0
  }
  say(.passed("gate: recorded for the tree \(tree)"))
  return 0
}

/// `path`, made empty with its folder when it is not there.
private func fileToAppend(_ path: String) throws -> URL {
  let file = URL(fileURLWithPath: path)
  if !FileManager.default.fileExists(atPath: path) {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: file)
  }
  return file
}

private func runQuickly(
  _ parts: [Part], _ repository: Repository, gate: String, say: @escaping (Line) -> Void
) throws -> Int32 {
  let files = try repository.files()
  try refuseAPathOfNoFile(gate, files, of: "the gate's own folder")
  let changed = try repository.changedSinceMain()
  let gateChanged = changed.contains { isInside($0, folder: gate) }
  if gateChanged {
    say(
      .passed(
        "gate: a quick run, and the gate's own folder \(gate) changed, so every test step runs"))
  }
  let ran = runParts(parts, changed: gateChanged ? nil : changed, files: files, say: say)
  guard ran.ends.isEmpty else {
    say(.failed("gate: a quick run: \(ran.ends.joined(separator: "; "))"))
    return 1
  }
  let skipped =
    ran.skipped.isEmpty
    ? "every test step ran"
    : "skipped \(ran.skipped.joined(separator: " ")), as nothing they read changed since main"
  say(.passed("gate: a quick run passed, which is no gate and records nothing: \(skipped)"))
  return 0
}
