import Foundation

/// Where the runs of `onegate test --all --note --unattended` keep what they printed, in the user's home folder.
let unattendedLogsInHome = ".cache/onegate/unattended"

/// What the words end with where no gate began, as with no swift on the PATH.
package func statusWhereNothingRan(_ words: [String]) -> Int32 {
  words.first == "test" && words.contains(Run.unattended) ? couldNotRun : 1
}

/// What stands before a run nobody watches: the commit it is of, and where its output goes.
private struct Ready {
  let repository: Repository
  let name: String
  let commit: String
  let logs: String
  /// The record of the commit's tree, and its lines before the run.
  let record: String
  let recorded: [String]
}

/// `onegate test --all --note --unattended`: the whole gate of HEAD, whose end is told by a note on the commit, an exit
/// status and the last lines printed, as another program sent it to this machine and nobody sees more. A pass is noted
/// as `--note` does; after a failure the failed steps run once more, and what failed is noted in `failuresRef`, or,
/// where it passed then or a try did not end by itself (`isOfTheCommit`), in `undecidedRef`. `program` is the file of
/// this one, which runs the gate, and `words` are those after `test`.
///
/// What a machine lacks (docker, memory, a name for git, a program a container can run) is looked at before the first run, and ends with `couldNotRun`:
/// noted as the commit's failure, it would keep the gate from a machine that has it.
func runUnattended(
  _ words: [String], in folder: String, home: String, program: String, say: @escaping (Line) -> Void
) -> Int32 {
  saidWhenSignalled(say: say) {
    do {
      let ready = try ready(words, in: folder, home: home, say: say)
      let name = ready.name
      let run = try inFolder { scratch in
        let stopped = "\(scratch)/stopped"
        return try wholeRun(by: program) { words in
          try WhereAGateStopped.nowhereItNames.write(to: stopped)
          var ran = try runOfAGate(
            words, of: name, in: ready.repository.root,
            environment: [WhereAGateStopped.variable: stopped], logs: ready.logs, say: say)
          ran.stopped = try WhereAGateStopped.read(from: stopped)
          return ran
        }
      }
      guard let run else {
        fatalError(
          "wholeRun(by:givesWay:firstEnded:_:) answers nil for a run that gives way, and none was asked to"
        )
      }
      return try told(run, ready, say: say)
    } catch {
      if let status = interruptedStatus { return status }
      say(
        .failed(
          "\(error)\ngate: the whole gate could not be run, so nothing is known of the commit and nothing is noted on it: "
            + "the lines above say why (exit status \(couldNotRun))"))
      return couldNotRun
    }
  }
}

private func ready(
  _ words: [String], in folder: String, home: String, say: (Line) -> Void
) throws -> Ready {
  _ = try Run.asked(by: words)
  let repository = try Repository(holding: folder)
  let name = try reviewedName(of: repository.root)
  guard let commit = try repository.commitOfTheFiles() else {
    throw Refused(
      "the files of \(repository.root) are not all as HEAD has them, and how the run ends is noted on HEAD: commit "
        + "them, or check the commit out in a clone or a worktree of its own (git status names them)"
    )
  }
  let systems = try systemsOfAGateThatReads(in: repository.root, asked: ["test"] + words, say: say)
  if let systems, !systems.contains(.current) {
    throw Refused(
      "the gate runs on \(systems.map(\.described).joined(separator: " and ")) alone, as \(said(.systems)) says, and "
        + "this is \(GateSystem.current.rawValue): run it there")
  }
  try refuseUnlessGitHasAName(in: repository.root)
  if GateSystem.current == .linux, !isInTheContainer {
    try refuseUnlessDockerAnswers()
    try ownProgramForTheContainer()
  }
  try waitForMemory(say: say)
  let logs = "\(home)/\(unattendedLogsInHome)"
  try FileManager.default.createDirectory(atPath: logs, withIntermediateDirectories: true)
  try deleteOldLogs(in: logs, say: say)
  guard let tree = repository.tree(of: commit) else {
    throw Refused("git gives no tree of the commit \(commit)")
  }
  let record = try repository.recordFile(of: tree)
  return Ready(
    repository: repository, name: name, commit: commit, logs: logs, record: record,
    recorded: try linesRecorded(in: record))
}

/// Nil where the description is refused, which is said: that is the commit's failure and none of the machine's, and the
/// gate ends with it itself.
private func systemsOfAGateThatReads(
  in root: String, asked words: [String], say: (Line) -> Void
) throws -> [GateSystem]? {
  do {
    return try descriptionOfTheGate(in: root, asked: words).systems
  } catch {
    try refuseIfInterrupted()
    say(
      .passed(
        "gate: \(descriptionFile) is refused, so which systems the gate runs on is not known, and the run below ends "
          + "with that refusal"))
    return nil
  }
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
private func deleteOldLogs(in folder: String, say: (Line) -> Void) throws {
  do {
    try removeOldLogs(in: folder, now: Date())
  } catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code)
  {
    say(
      .passed(
        "gate: another run deleted an old log of \(folder) at the same time, so the old ones after it are left to the "
          + "next run: \(error)"))
  }
}

private let notedAsUndecided =
  "It is noted on the commit, \(undecidedRef(of: .current)), as neither its pass nor surely its failure: onegate due "
  + "names the commit until \(undecidedAtMost) runs of it ended so."

/// Notes how the run ended, says it in the last lines, and answers its exit status.
private func told(_ run: WholeRun, _ ready: Ready, say: (Line) -> Void) throws -> Int32 {
  let (repository, commit) = (ready.repository, ready.commit)
  let of = "\(ready.name) at \(commit.prefix(12)) on \(GateSystem.current.rawValue)"
  let printed = "All it printed: \(run.logs.joined(separator: " and "))"
  let refusal: String?
  let noted: String
  let status: Int32
  let ended: String
  switch run.end {
  case .notForThisSystem:
    fatalError("ready(_:in:home:say:) refuses a gate that does not run on this system")
  case .passed where run.isNotNoted:
    say(
      .failed(
        "\(endOfOutput(text(ofLog: run.logs[0])))\n\(printed)\ngate: \(of) passed every step, and the note of it could not "
          + "be pushed, as said above: onegate test --all --note here pushes it and runs no step (exit status "
          + "\(passedWithNoNote))"))
    return passedWithNoNote
  case .passed:
    say(
      .passed(
        "\(printed)\ngate: \(of) passed every step, and origin has the note of it, \(noteRef(of: .current))"
      ))
    return 0
  case .passedAtTheSecondRun(let failed):
    // after a check the second run was of every step, whose pass the next --note would tell of with no step run
    try forgetPasses(in: ready.record, notIn: ready.recorded)
    refusal = try noteUndecided(run, of: commit, in: repository, at: Date())
    noted = notedAsUndecided
    (status, ended) = (passedAtTheSecondRunAlone, "\(failed), and passed when it ran once more")
  case .failed(let failed) where !isOfTheCommit(run.failures):
    refusal = try noteUndecided(run, of: commit, in: repository, at: Date())
    noted = notedAsUndecided
    (status, ended) = (1, failed)
  case .failed(let failed):
    refusal = try noteFailure(run.failures, of: commit, in: repository)
    noted =
      "The failure is noted on the commit, \(failuresRef): onegate due does not name the commit again, and onegate "
      + "passed says what failed."
    (status, ended) = (1, failed)
  }
  let teller = ToldBy(
    run: "onegate test --all --note \(Run.unattended) of \(of)",
    onceMended: "onegate due names its new tip",
    whatGivesAPass: "a run that passes at once gives it one, as onegate test --all --note does.",
    also: refusal.map {
      "How it ended is NOT noted on the commit, so onegate due names it again as if it had not run: \($0)"
    } ?? noted, tellsEachOutput: true)
  let commits = try commitsSinceAPass(to: commit, in: repository)
  say(.failed(message(of: run, by: teller, commits: commits)))
  say(.failed("gate: \(of): \(ended) (exit status \(status))"))
  return status
}

/// The commits since the newest before `commit` that this system noted a pass on, by origin's notes, as last fetched
/// where they cannot be fetched now, which is said. It throws for a signal alone: how the run ended is noted by then,
/// and is said though git lists none.
private func commitsSinceAPass(to commit: String, in repository: Repository) throws -> String {
  let ref = noteRef(of: .current)
  var notFetched = ""
  do {
    try repository.fetchNotes([ref])
  } catch {
    try refuseIfInterrupted()
    notFetched =
      "Origin's notes of passes could not be fetched, so the last full pass below is by those this clone had, and a newer "
      + "one may be missing: \(error)\n"
  }
  do {
    return notFetched
      + commitsSaid(
        since: try repository.newestCommit(with: ref, before: commit), to: commit,
        in: repository.root,
        none: "No commit this clone holds before it has a full pass noted on "
          + "\(GateSystem.current.rawValue), so none can be named.")
  } catch {
    try refuseIfInterrupted()
    return "\(notFetched)The commits since the last full pass cannot be named: \(error)"
  }
}

/// `onegate reads --note`: a look, and that it was noted on the commit in `readsRef`, by which `onegate due` knows when
/// the next is due. It is noted whatever the look found, but for one that a signal or an error of its own ended, and
/// ends as the look does; one that found nothing and could not be noted ends with `passedWithNoNote`.
func notingTheLook(
  in repository: Repository, say: (Line) -> Void, _ look: () throws -> Int32
) throws -> Int32 {
  // what this machine lacks says nothing of the commit, and noted it would keep the look from every other machine
  _ = try rootStraceCanTrace(in: repository)
  guard let commit = try repository.commitOfTheFiles(),
    let gate = repository.blob(descriptionFile, of: commit)
  else {
    throw Refused(
      "onegate reads --note notes its look on HEAD, and the files are not all as HEAD has them: commit them, or run "
        + "onegate reads, which notes nothing")
  }
  let ended = Result { try look() }
  let judged: Bool
  switch ended {
  case .success(0): judged = true
  case .failure(is ReadsMissAFile): judged = true
  case .failure(is NotJudged): judged = false
  case .success, .failure: return try ended.get()
  }
  try refuseIfInterrupted()
  let refusal = try pushed(
    line: try ReadsLook(gate: gate, at: Date(), judged: judged).line(), to: readsRef, of: commit,
    in: repository)
  guard let refusal else {
    say(
      .passed(
        "gate: this look at the reads is noted on \(commit.prefix(12)) and pushed, \(readsRef)"))
    return try ended.get()
  }
  say(
    .failed(
      "gate: origin has no note of this look at the reads, so onegate due names it again: \(refusal)"
    ))
  let status = try ended.get()
  return status == 0 ? passedWithNoNote : status
}
