import Foundation

/// Where the runs of `one-gate test --all --note --unattended` keep what they printed, in the user's home folder.
let unattendedLogsInHome = ".cache/one-gate/unattended"

/// Whether `words`, all that `one-gate` is given, ask for a run nobody watches, which starts the gates it tells the end of.
func asksForAnUnattendedRun(_ words: [String]) -> Bool {
  words.first == "test" && words.contains(Run.unattended)
}

/// What the words end with where no gate began, as with no swift on the PATH.
package func statusWhereNothingRan(_ words: [String]) -> Int32 {
  asksForAnUnattendedRun(words) ? couldNotRun : 1
}

/// What stands before a run nobody watches: the commit it is of, and where its output goes.
private struct Ready {
  /// The file of the program that runs the gate.
  let program: String
  let repository: Repository
  let name: String
  let commit: String
  let logs: String

  /// `app at 0123456789ab on Linux`, as each line of the run's end names what it is of.
  var of: String { "\(name) at \(commit.prefix(12)) on \(GateSystem.current.rawValue)" }
}

/// `one-gate test --all --note --unattended`: the whole gate of HEAD, whose end is told by a note on the commit, an exit
/// status and the last lines printed, as another program sent it to this machine and nobody sees more. A pass is noted
/// as `--note` does; after a failure the failed steps run once more, and what failed is noted in `failuresRef`, or,
/// where it passed then, a pass of every step was recorded meanwhile or the cause may be another than the commit
/// (`isOfTheCommit`), in `undecidedRef`: a pass after what may be of another cause is told as the latter, as nothing is
/// left to be looked for in the commit. `program` is the file of this one, which runs the gate, and `words` are those
/// after `test`.
///
/// What it needs (`NeedOfAnUnattendedRun`) is looked at before the first run, and what is lacking ends with `couldNotRun`.
func runUnattended(
  _ words: [String], in folder: String, home: String, program: String, say: @escaping (Line) -> Void
) -> Int32 {
  saidWhenSignalled(say: say) {
    var logs: [String] = []
    do {
      _ = try Run.asked(by: words)
      // for both runs of the gate, as another between them would write over what the first one built; each is told so, and
      // waits for nothing
      try holdTheCheckout(try Repository(holding: folder).root, givingWay: false, say: say)
      let ready = try ready(words, in: folder, home: home, program: program, say: say)
      let name = ready.name
      let run = try wholeRun(by: program, recordBefore: RecordBefore(in: ready.repository.root)) {
        words, variables in
        // the gate says there what it does, for one that waits for the checkout and for a signal's lines
        let place = "\(temporaryFolder())/what-the-gate-does"
        return try during(
          "the \(logs.isEmpty ? "first" : "second") try of the gate", inside: place
        ) {
          try runOfAGate(
            words, of: name, in: ready.repository.root,
            environment: variables.merging([
              holdsTheCheckoutVariable: "\(getpid())", placeVariable: place,
            ]) { $1 }, logs: ready.logs, began: { logs.append($0) }, say: say)
        }
      }
      guard let run else {
        fatalError(
          "wholeRun(by:recordBefore:givesWay:firstEnded:_:) answers nil for a run that gives way, and none was asked to"
        )
      }
      do { return try told(run, ready, say: say) } catch {
        // the end of a signal is told by itself below
        try refuseIfInterrupted()
        let came = whatItCameTo(run, ready)
        say(
          .failed(
            "gate: more of this end, which the last line says, is not known, as what is asked for it failed: \(error)"
          ))
        say(.failed("\(lineOfTheFiles(run.logs))\n\(came.said) (exit status \(came.status))"))
        return came.status
      }
    } catch {
      let status = interruptedStatus
      if status == nil { say(.failed("\(error)")) }
      if !logs.isEmpty { say(.failed(lineOfTheFiles(logs))) }
      if let status { return status }
      say(
        .failed(
          "gate: the whole gate could not be run, so nothing is known of the commit and nothing is noted on it: "
            + "the lines above say why (exit status \(couldNotRun))"))
      return couldNotRun
    }
  }
}

private func ready(
  _ words: [String], in folder: String, home: String, program: String, say: (Line) -> Void
) throws -> Ready {
  let repository = try Repository(holding: folder)
  let logs = "\(home)/\(unattendedLogsInHome)"
  for need in NeedOfAnUnattendedRun.allCases {
    try need.ensureItIsMet(in: repository, asked: ["test"] + words, logs: logs, say: say)
  }
  try deleteOldLogs(in: logs, say: say)
  // asked again, as a file may have changed in the wait for memory
  return Ready(
    program: program, repository: repository, name: try reviewedName(of: repository.root),
    commit: try commitToNoteOn(in: repository), logs: logs)
}

private let notedAsUndecided =
  "It is noted on the commit, \(undecidedRef(of: .current)), as neither its pass nor surely its failure: one-gate due "
  + "names the commit, while it is main's tip, until \(undecidedAtMost) runs of it ended so, and from then on prints "
  + "undecidedOnOwnMachine for it, at which somebody is to read the output."

/// How the last line of a run that came to its end begins, and its exit status: by the run alone, so that nothing that is
/// asked after it changes either.
private func whatItCameTo(_ run: WholeRun, _ ready: Ready) -> (said: String, status: Int32) {
  let beginning = "gate: \(ready.of)"
  func after(_ failed: String, _ then: String) -> (String, Int32) {
    (
      "\(beginning): \(failed), and \(then)",
      isOfTheCommit(run.failures) ? passedAtTheSecondRunAlone : notSurelyTheCommits
    )
  }
  switch run.end {
  case .notForThisSystem:
    fatalError("ready(_:in:home:program:say:) refuses a gate that does not run on this system")
  case .passed where run.isNotNoted:
    return ("\(beginning) passed every step, and origin has no note of it", passedWithNoNote)
  case .passed:
    return (
      "\(beginning) passed every step, and origin has the note of it, \(noteRef(of: .current))", 0
    )
  case .passedAtTheSecondRun(let failed): return after(failed, "passed when it ran once more")
  case .foundAPass(let failed): return after(failed, run.failures[0].whosePass)
  case .failed(let failed):
    return ("\(beginning): \(failed)", isOfTheCommit(run.failures) ? 1 : notSurelyTheCommits)
  }
}

/// Notes how the run ended, says it in the last lines, and answers its exit status.
private func told(_ run: WholeRun, _ ready: Ready, say: (Line) -> Void) throws -> Int32 {
  let (repository, commit) = (ready.repository, ready.commit)
  let files = lineOfTheFiles(run.logs)
  let refusal: String?
  let noted: String
  let (came, status) = whatItCameTo(run, ready)
  var inPlaceOfAMend: String?
  let isTheCommits = isOfTheCommit(run.failures)
  switch run.end {
  case .notForThisSystem:
    fatalError("whatItCameTo(_:_:) answers for no run of another system")
  case .passed where run.isNotNoted:
    say(.failed(endOfOutput(run.logs[0])))
    let does = try whatNotingAgainDoes(
      in: repository.root, elseSaying: "notes it, and runs no step where the pass is recorded")
    say(
      .failed(
        "\(files)\n\(came), for what is said above: once that is mended, "
          + "\(typedToNoteThePass(by: ready.program)) here \(does) (exit status \(status))"))
    return status
  case .passed:
    say(.passed("\(files)\n\(came)"))
    return status
  case .passedAtTheSecondRun, .foundAPass:
    // at a pass found no pass is noted from here either: a step failed all the same, which exit status 0 would hide, and
    // the next --note of this clone finds that pass and notes it, with no step run
    refusal = try noteUndecided(run, of: commit, in: repository, at: Date(), say: say)
    noted = notedAsUndecided
    if !isTheCommits {
      let isAPassFound = if case .foundAPass = run.end { true } else { false }
      inPlaceOfAMend =
        nothingIsWrong + "the first run, and "
        + "\(isAPassFound ? "the files have a pass" : "the second passed"): mend nothing of it."
    }
  case .failed where !isTheCommits:
    refusal = try noteUndecided(run, of: commit, in: repository, at: Date(), say: say)
    noted = notedAsUndecided
    inPlaceOfAMend = saidInPlaceOfAMend(ofUndecided: run.failures)
  case .failed:
    refusal = try noteFailure(run.failures, of: commit, in: repository, say: say)
    noted =
      "The failure is noted on the commit, \(failuresRef): one-gate due does not name the commit again, and one-gate "
      + "passed says what failed."
  }
  let teller = ToldBy(
    run: "one-gate test --all --note \(Run.unattended) of \(ready.of)",
    onceMended: "one-gate due names its new tip", inPlaceOfAMend: inPlaceOfAMend,
    whatGivesAPass: "a run that passes at once gives it one, as one-gate test --all --note does.",
    also: refusal.map {
      "How it ended is NOT noted on the commit, so one-gate due names it again as if it had not run: \($0)"
    } ?? noted, readFrom: .itsEnd)
  let commits = try commitsSinceAPass(to: commit, in: repository)
  say(.failed(message(of: run, by: teller, commits: commits)))
  say(.failed("\(came) (exit status \(status))"))
  return status
}

private let nothingIsWrong =
  "Nothing is wrong with the commit for all that is known, as the machine, the network or the crash of another "
  + "repository's test program may have ended "

/// Of a run that passed at neither try and is not surely the commit's failure (`isOfTheCommit`).
func saidInPlaceOfAMend(ofUndecided failures: [Failure]) -> String {
  let ofItsOwn = failures.filter { isOfTheCommit([$0]) }
  if !ofItsOwn.isEmpty, failures.contains(where: \.stopped.isOfAnothersCrash) {
    return
      "One try of it failed for the crash of another repository's test program alone, and the other for what the "
      + "output above says, which may be the commit's: read it."
  }
  return
    nothingIsWrong
    + "the run: mend nothing of it, unless the output above says that a file of it is at fault: a fault of \(containerFile) that keeps "
    + "its image from being built or its container from starting ends so too."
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
        none:
          "None of the last \(commitsLookedBack) commits that this clone holds, the most that are looked at, has a full pass "
          + "noted on \(GateSystem.current.rawValue), so none can be named, and "
          + "whether an older one has is not known: git log --notes=\(ref) shows the note of each."
      )
  } catch {
    try refuseIfInterrupted()
    return "\(notFetched)The commits since the last full pass cannot be named: \(error)"
  }
}

/// `one-gate reads --note`: a look, and that it was noted on the commit in `readsRef`, by which `one-gate due` knows when
/// the next is due. It is noted whatever the look found, but for one that a signal or an error of its own ended, and
/// ends as the look does; one that found nothing and could not be noted ends with `passedWithNoNote`.
func notingTheLook(
  in repository: Repository, say: (Line) -> Void, _ look: () throws -> Int32
) throws -> Int32 {
  // what this machine lacks, or that this process is traced already, says nothing of the commit, and noted it would keep
  // the look from every other machine
  _ = try rootStraceCanTrace(in: repository)
  guard let commit = try repository.commitOfTheFiles(),
    let gate = try repository.blob(descriptionFile, of: commit)
  else {
    throw Refused(
      "one-gate reads --note notes its look on HEAD, and the files are not all as HEAD has them: commit them, or run "
        + "one-gate reads, which notes nothing")
  }
  let ended = Result { try look() }
  let judged: Bool
  switch ended {
  case .success(0): judged = true
  case .failure(is ReadsMissAFile): judged = true
  case .failure(is NotJudged): judged = false
  case .success, .failure: return try ended.get()
  }
  let refusal = try pushed(
    line: try ReadsLook(gate: gate, at: Date(), judged: judged).line(), to: readsRef, of: commit,
    in: repository, say: say)
  guard let refusal else {
    say(
      .passed(
        "gate: this look at the reads is noted on \(commit.prefix(12)) and pushed, \(readsRef)"))
    return try ended.get()
  }
  say(
    .failed(
      "gate: origin has no note of this look at the reads, so one-gate due names it again: \(refusal)"
    ))
  let status = try ended.get()
  return status == 0 ? passedWithNoNote : status
}
