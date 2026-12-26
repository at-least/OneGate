import Foundation

/// What a run nobody watches needs of its checkout and its machine, in the README's words for it, looked at in this order
/// before the run begins. One that is lacking ends it with `couldNotRun` and is noted nowhere: noted as the commit's
/// failure, it would keep the gate from a machine that has it.
enum NeedOfAnUnattendedRun: String, CaseIterable {
  case noTracer = "on Linux, a process that nothing traces, as strace does"
  case origin = "an origin whose address names the repository"
  case files = "the files as the commit has them, as how the run ends is noted on it"
  case description = "a `one-gate.json` that this OneGate reads, and that names this system"
  case name = "a name and an address for git (`git config user.name`, `user.email`)"
  case docker = "on Linux, a docker that answers"
  case program =
    "on Linux, a `one-gate` a container can run: one built with Swift's libraries in it"
  case memory = "free memory, as much as `memoryForARun` in Sources/OneGate/Memory.swift"
  case logs = "a home folder it can keep its output in"

  /// Refuses the run where the need is not met and cannot be: free memory is waited for, and the folder of `logs` is made.
  func ensureItIsMet(
    in repository: Repository, asked words: [String], logs: String, say: (Line) -> Void
  ) throws {
    let beginsAContainer = GateSystem.current == .linux && !isInTheContainer
    switch self {
    case .noTracer: try refuseANoteWhereTraced()
    case .origin: _ = try reviewedName(of: repository.root)
    case .files: _ = try commitToNoteOn(in: repository)
    case .description:
      // one-gate due names only commits whose file it reads itself, so what is refused here is read by another OneGate
      // than this machine's, or the run was started by hand
      let systems = try descriptionOfTheGate(in: repository.root, asked: words).systems
      guard systems.contains(.current) else {
        throw Refused(
          "the gate runs on \(systems.map(\.described).joined(separator: " and ")) alone, as \(said(.systems)) says, "
            + "and this is \(GateSystem.current.rawValue): run it there")
      }
    case .name: try refuseUnlessGitHasAName(in: repository.root)
    case .docker:
      // refuses a docker that does not answer; the driver it answers is the run's to ask for
      if beginsAContainer { try dockersCgroupDriver() }
    case .program: if beginsAContainer { try ownProgramForTheContainer() }
    case .memory: try waitForMemory(say: say)
    case .logs:
      try FileManager.default.createDirectory(atPath: logs, withIntermediateDirectories: true)
    }
  }
}

/// HEAD, where the files are as it has them.
func commitToNoteOn(in repository: Repository) throws -> String {
  guard let commit = try repository.commitOfTheFiles() else {
    throw Refused(
      "the files of \(repository.root) are not all as HEAD has them, and how the run ends is noted on HEAD: commit "
        + "them, or check the commit out in a clone or a worktree of its own (git status names them)"
    )
  }
  return commit
}

/// A note is a commit of git's, which it makes for nobody it has no name and no address of: asked before the run, as it
/// would be lost after it. The committer's and the author's are two, as a variable may give one alone.
private func refuseUnlessGitHasAName(in root: String) throws {
  do {
    for name in ["GIT_COMMITTER_IDENT", "GIT_AUTHOR_IDENT"] {
      _ = try answer(git(["var", name]), in: root)
    }
  } catch {
    try refuseIfInterrupted()
    throw Refused(
      """
      git has no name and address to note the run's end with, so it was not begun: give this checkout both, as
      git config user.name "<the machine's name>"
      git config user.email "<an address, as gate@example.com>"
      git said: \(error)
      """)
  }
}

/// Another run of this machine may delete the same log at the same moment: what is left then is the next run's to delete.
func deleteOldLogs(
  in folder: String, modified: (_ log: String) throws -> Date? = modificationDate(of:),
  say: (Line) -> Void
) throws {
  do {
    try removeOldLogs(in: folder, now: Date(), modified: modified)
  } catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code)
  {
    say(
      .passed(
        "gate: another run deleted an old log of \(folder) at the same time, so the old ones after it are left to the "
          + "next run: \(error)"))
  }
}
