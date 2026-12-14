import Foundation

// What a run is given of the repository: the tree of its files, the record of the trees that passed, and the paths
// changed since main.

/// How much of the gate a run is.
public enum Run: Sendable {
  /// Every check and every test step, unless the tree of the files already passed them on this system: a pass is
  /// recorded for the tree.
  case whole
  /// Every check, and the test steps that read a path changed since the branch left main, uncommitted and untracked
  /// files counted. `gate` is the gate's own folder: a change in it runs every step, as does a tree whose files may
  /// have changed unseen (`whole` records no pass of one). A quick pass is no gate and records nothing, as a step that
  /// names too few paths is skipped unseen.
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

/// The version `swift --version` names in its "Swift version" line, or nil when it names none.
func swiftVersion(in printed: String) -> String? {
  guard let start = printed.range(of: "Swift version ") else { return nil }
  return printed[start.upperBound...].split(separator: " ").first.map(String.init)
}

/// What a pass is recorded on: the system, and the Swift on the PATH, which builds and tests the parts, so that
/// another Swift runs them again.
private func toolchain() throws -> String {
  // its errors with it: the Swift of macOS writes its driver's version there, with no newline, and the gate's own
  // output would carry it
  let (end, printed) = try attempt(["swift", "--version"])
  guard end == .exited(0) else { throw Refused("swift --version ended with \(end): \(printed)") }
  guard let version = swiftVersion(in: printed) else {
    throw Refused(
      "swift --version printed no Swift version, which the record is kept for: \(printed)")
  }
  return "\(system), Swift \(version)"
}

/// The repository that holds `folder`: its files' tree, its record, and what changed since main.
struct Repository {
  /// The folder of its root: every path a step reads is relative to it.
  let root: String

  init(holding folder: String) throws {
    do {
      root = try answer(git(["rev-parse", "--show-toplevel"]), in: folder)
    } catch let error as Refused where error.end != nil {
      // git ran and said no; one that cannot start says why itself
      throw Refused(
        "no git repository holds \(folder): run the gate in the repository's checkout (git rev-parse: \(error))"
      )
    }
  }

  /// Writes the tree of the files as they are, untracked ones that git does not ignore with them: the tree a commit
  /// of them all would have, written through an index of its own so that the repository's stays as it is. With it,
  /// why it may not be the files, or nil: a repository inside them (a submodule, or a clone git adds as one) is held
  /// only as its commit, git reads no file it is told to take as unchanged, and a file git cannot add is not in the
  /// tree.
  func writeTree() throws -> (id: String, untrustedBecause: String?) {
    try inFolder { scratch in
      let index = "\(scratch)/index"
      let own = try read(["rev-parse", "--path-format=absolute", "--git-path", "index"])
      // a copy keeps what git knows of each file's times, so files that did not change are not read again
      if FileManager.default.fileExists(atPath: own) {
        try FileManager.default.copyItem(atPath: own, toPath: index)
        // with its time: git reads again a file written in the second its index was, which a newer copy would hide
        let written = try FileManager.default.attributesOfItem(atPath: own)[.modificationDate]
        try FileManager.default.setAttributes(
          [.modificationDate: written ?? Date.distantPast], ofItemAtPath: index)
      }
      // every file git can add is added, so the tree is written of the rest
      let added = try attempt(
        git(
          ["-c", "advice.addEmbeddedRepo=false", "add", "--all", "--ignore-errors"], index: index),
        in: root)
      let id = try read(["write-tree"], index: index)
      let staged = paths(try read(["ls-files", "--stage", "-z"], index: index))
      let tagged = paths(try read(["ls-files", "-v", "-z"], index: index))
      return (id, untrustedBecause(added: added, staged: staged, tagged: tagged))
    }
  }

  /// The file that records the passes of `tree`: in git's own folder, which every worktree of this clone shares and
  /// no commit holds.
  func recordFile(of tree: String) throws -> String {
    let common = try read(["rev-parse", "--path-format=absolute", "--git-common-dir"])
    return "\(common)/gate-records/\(tree)"
  }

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

  /// What git prints for `words`, with `index` read instead of the repository's index; a failure is named by its git
  /// words, not by what runs git.
  @discardableResult
  private func read(_ words: [String], index: String? = nil) throws -> String {
    do {
      return try answer(git(words, index: index), in: root)
    } catch {
      throw Refused("git \(words.joined(separator: " ")) failed in \(root): \(error)")
    }
  }

  private func paths(_ output: String) -> [String] {
    output.split(separator: "\0").map(String.init)
  }
}

/// Why the tree `writeTree` wrote may not be the files, or nil: git could not add every file (`added`, what `attempt`
/// answered of it), a repository is staged inside them (`staged`, `ls-files --stage`'s lines), or git is told to take
/// a file as unchanged (`tagged`, `ls-files -v`'s lines).
func untrustedBecause(
  added: (end: End, text: String), staged: [String], tagged: [String]
) -> String? {
  guard added.end == .exited(0) else {
    return "git cannot add every file to the tree: \(added.text)"
  }
  if let inner = staged.first(where: { $0.hasPrefix("160000 ") }) {
    let path = inner.split(separator: "\t").last ?? ""
    return "\(path) is a repository inside the files, whose files no tree holds"
  }
  if let unread = tagged.first(where: { $0.first.map { $0.isLowercase || $0 == "S" } == true }) {
    return
      "git is told to take \(unread.dropFirst(2)) as unchanged (assume-unchanged or skip-worktree)"
  }
  return nil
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
/// when every part passed, or the tree already had; 128 and the signal's number, as a shell says a signal's end, when
/// one asked the gate to end, once the part under way unwound, and no part after it ran. Each part's name is one word,
/// as the record and the last line list them. Each line is given to `say`, OneGate's own unless a test keeps them.
public func runGate(
  _ parts: [Part], repository: String, run: Run, say: @escaping (Line) -> Void = say
) -> Int32 {
  do {
    if let why = parts.lazy.compactMap({ nameRefusal($0.name, of: "part") }).first {
      throw Refused(why)
    }
    let repository = try Repository(holding: repository)
    let status =
      switch run {
      case .whole: try runWhole(parts, in: repository, say: say)
      case .quick(let gate): try runQuickly(parts, in: repository, gate: gate, say: say)
      }
    // a signal while the pass was recorded is an end of the run too
    try refuseIfInterrupted()
    return status
  } catch {
    if let status = interruptedStatus { return status }
    say(.failed("gate: \(error)"))
    return 1
  }
}

private func runWhole(
  _ parts: [Part], in repository: Repository, say: @escaping (Line) -> Void
) throws -> Int32 {
  let names = parts.map(\.name).joined(separator: " ")
  let (tree, untrusted) = try repository.writeTree()
  if let untrusted {
    say(.passed("gate: no record is read or written, as \(untrusted)"))
    return try passed(parts, in: repository, named: names, say: say) ? 0 : 1
  }
  let on = try toolchain()
  let entry = entry(of: parts.map(\.name), on: on)
  let record = try repository.recordFile(of: tree)
  if try recordHolds(record, entry: entry) {
    say(
      .passed(
        "gate: \(names) already passed on \(on) for the tree \(tree), so nothing ran: delete \(record) to run "
          + "them again"))
    return 0
  }
  guard try passed(parts, in: repository, named: names, say: say) else { return 1 }
  do {
    let (now, untrustedNow) = try repository.writeTree()
    if let untrustedNow {
      say(.passed("gate: the pass is recorded for no tree, as \(untrustedNow) since it began"))
      return 0
    }
    guard now == tree else {
      let files = try repository.changed(from: tree, to: now)
      say(
        .passed(
          "gate: the pass is recorded for no tree, as files changed while it ran: "
            + files.joined(separator: " ")))
      return 0
    }
    let handle = try FileHandle(forWritingTo: try createIfMissing(record))
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data((entry + "\n").utf8))
  } catch {
    // a signal is no failure to record: the gate ends with it
    if isInterrupted { throw error }
    say(.passed("gate: the pass is recorded for no tree, as recording it failed: \(error)"))
    return 0
  }
  say(.passed("gate: recorded for the tree \(tree)"))
  return 0
}

/// Runs the parts whole and says the gate's verdict of them: whether every part passed.
private func passed(
  _ parts: [Part], in repository: Repository, named names: String, say: @escaping (Line) -> Void
) throws -> Bool {
  let ran = try runParts(parts, running: .every, files: try repository.files(), say: say)
  guard ran.ends.isEmpty else {
    say(.failed("gate: \(ran.ends.joined(separator: "; "))"))
    return false
  }
  say(.passed("gate: every part passed: \(names)"))
  return true
}

/// The record's line for a pass of the parts named `names` on `toolchain`.
private func entry(of names: [String], on toolchain: String) -> String {
  "\(toolchain): \(names.joined(separator: " "))"
}

private func recordHolds(_ record: String, entry: String) throws -> Bool {
  guard FileManager.default.fileExists(atPath: record) else { return false }
  return try String(contentsOfFile: record, encoding: .utf8).split(separator: "\n").contains(
    Substring(entry))
}

/// Whether a whole run of the parts named `names`, in their order, passed on this system and its Swift for the files of
/// the repository that holds `repository` as they are now, uncommitted ones with them: what a release asks before it
/// builds. The record keeps the parts' names alone. Refuses a tree that may not be the files, which no run records. A
/// release that builds a commit refuses files that differ from it first: their pass is not the commit's.
public func passIsRecorded(_ names: [String], repository: String) throws -> Bool {
  if let why = names.lazy.compactMap({ nameRefusal($0, of: "part") }).first { throw Refused(why) }
  let repository = try Repository(holding: repository)
  let (tree, untrusted) = try repository.writeTree()
  if let untrusted {
    throw Refused(
      "no pass is recorded for the files of \(repository.root), as \(untrusted): no run records one until that "
        + "is mended")
  }
  return try recordHolds(
    try repository.recordFile(of: tree), entry: entry(of: names, on: try toolchain()))
}

/// `path`, made empty with its folder when it is not there.
private func createIfMissing(_ path: String) throws -> URL {
  let file = URL(fileURLWithPath: path)
  if !FileManager.default.fileExists(atPath: path) {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: file)
  }
  return file
}

private func runQuickly(
  _ parts: [Part], in repository: Repository, gate: String, say: @escaping (Line) -> Void
) throws -> Int32 {
  let files = try repository.files()
  if !files.contains(where: { isInside($0, folder: gate) }) {
    throw Refused(
      "Run.quick(gate: \"\(gate)\") names no file of the repository: give the gate's own folder from the "
        + "repository's root, as git ls-files prints it")
  }
  let changed = try repository.changedSinceMain()
  // a file git does not read, or a repository inside the files, may have changed unseen
  let why =
    changed.contains { isInside($0, folder: gate) }
    ? "the gate's own folder \(gate) changed" : try repository.writeTree().untrustedBecause
  if let why {
    say(.passed("gate: a quick run, and \(why), so every test step runs"))
  }
  let ran = try runParts(
    parts, running: why == nil ? .quick(changed: changed) : .every, files: files, say: say)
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
