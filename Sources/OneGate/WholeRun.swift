package import Foundation

/// How a whole gate ended that a program ran and nobody watched, its failed steps run once more: `one-gate test-main`'s
/// and `one-gate test --all --note --unattended`'s.
package enum RunEnd: Codable, Equatable {
  case passed
  /// The gate says that it runs on other systems alone.
  case notForThisSystem
  /// Each step that failed ran once more, and passed.
  case passedAtTheSecondRun(failed: String)
  /// None ran once more, as a pass of every step for the same files was recorded once the run had begun: by another run on
  /// the machine, or by its own first try, which failed after that (`Failure.whosePass`).
  case foundAPass(failed: String)
  case failed(at: String)
}

/// For a gate that hangs: each program it starts has a bound of its own, and its wait for an agent's run counts too.
private let longestRun = 3 * 3600
/// A gate that is ended gives the run in a container `secondsAGateHasToEnd`, the longest any program of its has, then
/// ends what that left and cleans up. A cleanup's own bounds may be longer (`dockerDeletesWithin` is), so one that is not
/// over by then is cut off as the gate is killed: it begins nothing more and says nothing of what it left, and the program
/// it waited for, which leads a group of its own, runs on with no bound. The next run in a container deletes the
/// container, the image and the folder of a run whose process is gone (`removeWhatEndedRunsLeft`), and the next on a
/// simulator deletes the simulators of one (`deleteAbandoned`, `deleteHalfMade`), and the next of any
/// subcommand that makes a temporary folder its own (`inAFolderOfItsOwn`). A ref that a note was built in (`pushNote`) stays, as no run looks for it.
package let graceOfAGate = 120
private let logsKept: TimeInterval = 14 * 24 * 3600

/// One run of a gate, a program of its own, that came to its end.
package struct GateRun {
  package let end: End
  /// The file that holds all it printed.
  package let log: String
  /// It ended for another run, or with the machine's SIGTERM.
  package let gaveWay: Bool
  /// By the gate's own word.
  let stopped: WhereAGateStopped

  /// The status of a run that ended by itself; nil where a signal or its bound ended it, or a program of its that was
  /// ended by a signal.
  var ownStatus: Int32? {
    guard case .exited(let status) = end, status <= 128 else { return nil }
    return status
  }

  /// What its steps did after which the gate, though each of them passed, gave no pass; nil where it stopped elsewhere or
  /// did not end by itself.
  var didAtTheEnd: StopAfterTheParts? {
    guard ownStatus != nil, case .afterItsLastPart(let why) = stopped else { return nil }
    return why
  }
}

/// Runs `words`, a gate's, in `folder`, all it prints in a new file of the folder `logs`; `name` is the repository's.
/// `began` is told that file once the gate has started, as where a signal comes there is no run to answer. `bound` is
/// `longestRun` but in a test, which gives a shorter one.
///
/// The gate is given a file beside that one to say in where it stopped, which is read here, so that no caller starts one
/// without it. The file stays as long as the output does: a folder of this call's own could not be removed where the
/// process has no file left to open, and the run would be lost with that error.
package func runOfAGate(
  _ words: [String], of name: String, in folder: String, environment: [String: String] = [:],
  logs: String, stoppingAfter bound: Int = longestRun,
  began isTold: (_ log: String) -> Void = { _ in }, say: (Line) -> Void
) throws -> GateRun {
  let at = Date().formatted(.iso8601.timeSeparator(.omitted))
  let stem =
    "\(logs)/\(name)-\(at)-\(words.contains("--all") ? "all" : words.contains("reads") ? "reads" : "again")"
  // a second run begun in the same second keeps the first one's log
  var path = "\(stem).txt"
  var count = 1
  while FileManager.default.fileExists(atPath: path) {
    count += 1
    path = "\(stem)-\(count).txt"
  }
  say(.passed("\(name): \(words.joined(separator: " ")) began, its output in \(path)"))
  let began = ContinuousClock.now
  let whereItStopped = "\(path).stopped"
  let running = try Running(
    gate: words, in: folder,
    environment: .ofThisProcess(
      adding: environment.merging([whereItStoppedVariable: whereItStopped]) { $1 }),
    output: .file(path), errors: .file(path), endingWithin: graceOfAGate)
  isTold(path)
  // one that hangs is judged by its bound where the processes cannot be read too, or it would be run again as one that
  // told nothing
  let (end, mayStillRun) = try running.waitTellingWhatMayStillRun(stoppingAfter: bound)
  // at a signal to this program the gate was asked to end, so its end says nothing of the commit
  try refuseIfInterrupted()
  say(.passed("\(name): it ended with \(end) after \(seconds(since: began))s"))
  if let mayStillRun { say(.failed("\(name): \(mayStillRun)")) }
  let gaveWay = words.contains("--give-way") && end == .exited(128 + SIGTERM)
  if gaveWay {
    say(.passed("\(name): it gave way, and is begun again at a later look"))
  }
  return GateRun(
    end: end, log: path, gaveWay: gaveWay, stopped: try WhereAGateStopped.read(from: whereItStopped)
  )
}

package func removeOldLogs(
  in folder: String, now: Date,
  modified: (_ log: String) throws -> Date? = modificationDate(of:)
) throws {
  for name in try FileManager.default.contentsOfDirectory(atPath: folder) {
    let path = "\(folder)/\(name)"
    if let made = try modified(path), now.timeIntervalSince(made) > logsKept {
      try FileManager.default.removeItem(atPath: path)
    }
  }
}

package func modificationDate(of file: String) throws -> Date? {
  try FileManager.default.attributesOfItem(atPath: file)[.modificationDate] as? Date
}

/// A whole gate that came to its end, with the second run a failure has.
package struct WholeRun {
  package let end: RunEnd
  /// It passed, and origin has no note of it.
  package let isNotNoted: Bool
  /// Of each run that failed.
  package let failures: [Failure]
  package let logs: [String]
}

/// Runs a whole gate by `run`, which is given the words and the variables the gate is started with beside them, and after
/// a failure the failed steps once more; nil where a run gave way. The variables tell the second try that it is one
/// (`SecondTry`), which records no pass. `oneGate` is the program's file, and `recordBefore` what the record held before the run. `firstEnded` is told, before a second run begins, whether the first passed and has no note: the
/// second may give way or not come to an end.
package func wholeRun(
  by oneGate: String, recordBefore: RecordBefore, givesWay: Bool = false,
  firstEnded: (_ isNotNoted: Bool) -> Void = { _ in },
  _ run: (_ words: [String], _ variables: [String: String]) throws -> GateRun
) throws -> WholeRun? {
  let gives = givesWay ? ["--give-way"] : []
  let first = try run([oneGate, "test", "--all", "--note"] + gives, [:])
  if first.gaveWay { return nil }
  let isNotNoted = first.end == .exited(passedWithNoNote)
  firstEnded(isNotNoted)
  if first.end == .exited(0) || isNotNoted {
    return WholeRun(end: .passed, isNotNoted: isNotNoted, failures: [], logs: [first.log])
  }
  // ended at its bound, it is not given as long again
  if case .stopped(let seconds) = first.end {
    let bound = "its bound of \(seconds)s, where it was ended"
    let failure = Failure(
      key: bound, told: bound, isSaidByItsOutput: false, run: first)
    return WholeRun(
      end: .failed(at: bound), isNotNoted: false, failures: [failure], logs: [first.log])
  }
  let failed = failure(of: first)
  // the steps that failed, where the first try ran: on Linux in a container of their own. A run that named no step is run
  // again too: a file that is not there and a docker that does not answer end it with the same exit status, and docker may
  // answer by then. Never with --note: a pass at the second run is left to chance, and GitHub is not to take it as a pass
  let secondTry = SecondTry(
    steps: first.ownStatus == nil ? nil : first.stopped.stepsToRunAgain,
    checks: first.stopped.checksThatEndedIt,
    // one that ran nothing for a pass found no fault in what that pass says
    notCounted: first.stopped == .atARecordedPass ? nil : recordBefore, isInANewContainer: false)
  let second = try run(
    [oneGate] + secondTry.words + (secondTry.steps == nil ? gives : []),
    [secondTryVariable: try secondTry.value()])
  if second.gaveWay { return nil }
  let logs = [first.log, second.log]
  if second.end == .exited(0) {
    // it ends with 0 only once each step it was told to run did run, or at a pass
    return WholeRun(
      end: second.stopped == .atARecordedPass
        ? .foundAPass(failed: failed.key) : .passedAtTheSecondRun(failed: failed.key),
      isNotNoted: false, failures: [failed], logs: logs)
  }
  let failedAgain = failure(of: second)
  return WholeRun(
    end: .failed(at: failedAgain.key), isNotNoted: false, failures: [failed, failedAgain],
    logs: logs)
}

/// What the gate's last lines say of its end, read by `saidIn` in the file of all it printed; where a signal, the machine
/// or the bound ended it, what it printed last holds a time or a size, and the end alone is the same each time.
package func whatFailed(_ run: GateRun, saidIn: (_ log: String) -> String) -> String {
  run.ownStatus == nil
    ? "\(noStepNamed), as it ended with \(run.end)" : saidIn(run.log)
}

/// A run's failure, as it is kept and as its message tells it.
package struct Failure {
  /// What `RunEnd` keeps of it.
  let key: String
  let told: String
  /// The gate ended by itself and named no step, so what it printed last says why.
  let isSaidByItsOutput: Bool
  let run: GateRun

  var stopped: WhereAGateStopped { run.stopped }

  /// What is said of the pass that the second try found after it.
  var whosePass: String {
    stopped.isAtAPass
      ? "every step had passed before that, by the pass recorded"
      : "another run passed every step"
  }
}

private func failure(of run: GateRun) -> Failure {
  if let why = run.didAtTheEnd {
    return Failure(key: why.said, told: why.said, isSaidByItsOutput: true, run: run)
  }
  var isSaidByItsOutput = false
  let key = whatFailed(run) { log in
    isSaidByItsOutput = run.stopped.steps == nil
    let key = failureKey(of: run.stopped.steps, inEndOf: log)
    // another failure than the same step's own, which is told though this one was
    return run.stopped.isOfAnothersCrash
      ? "\(key), for the crash of another repository's test program" : key
  }
  return Failure(
    key: key, told: isSaidByItsOutput ? noStepNamed : key, isSaidByItsOutput: isSaidByItsOutput,
    run: run)
}

/// What a run is said to have failed at where neither it nor its last lines name a step or say what kept its pass from it
/// after the last: refused before any, or ended by an error of its own.
let noStepNamed = "no step it names"

/// The line that names the files of all that the runs of a gate printed: a program that starts gates finds them by the
/// last line that begins so, as what a step printed, which may stand before it, may hold one too.
package func lineOfTheFiles(_ logs: [String]) -> String {
  "All it printed: \(logs.joined(separator: " and "))"
}

/// Which end of a message is sure to reach its reader, and so holds what did not pass and what is wanted.
package enum ReadFrom {
  /// Of a message by itself: what a run printed stands last, and only where the gate named no step.
  case itsTop
  /// Of the last lines a program prints, whose reader may have kept the end alone: what each run printed stands first.
  case itsEnd
}

/// What the message of a run that did not pass says otherwise for each program that runs one.
package struct ToldBy {
  /// `The background's one-gate test --all on app's main at 0123456789ab`.
  let run: String
  /// What runs main again once the mend is on it, and that sees no other mend: `the background tries main again by
  /// itself`.
  let onceMended: String
  /// What is wanted of a failure that is not surely the commit's (`isOfTheCommit`); nil where a mend is.
  let inPlaceOfAMend: String?
  /// What gives the commit a pass that passed at the second run alone.
  let whatGivesAPass: String
  /// What else its reader is to know, a line or more.
  let also: String
  let readFrom: ReadFrom

  package init(
    run: String, onceMended: String, inPlaceOfAMend: String?, whatGivesAPass: String,
    also: String, readFrom: ReadFrom
  ) {
    self.run = run
    self.onceMended = onceMended
    self.inPlaceOfAMend = inPlaceOfAMend
    self.whatGivesAPass = whatGivesAPass
    self.also = also
    self.readFrom = readFrom
  }
}

/// What a reader needs who sees nothing else of a run that did not pass; empty for one that did. `commits` says those
/// since the last pass (`commitsSaid`), and is asked where there is a message alone.
package func message(
  of run: WholeRun, by teller: ToldBy, commits: @autoclosure () -> String
) -> String {
  let failed = run.failures.map(\.told).joined(separator: "; run once more, it ended so: ")
  let namesNoStep = run.failures.last?.isSaidByItsOutput == true
  let isReadFromItsEnd = teller.readFrom == .itsEnd
  let output = isReadFromItsEnd ? "above" : "below"
  let noNoteOfAPass =
    "The commit has no note of a pass, which a release of it needs: \(teller.whatGivesAPass)"
  let chance =
    namesNoStep
    ? "So what it printed last, \(output), is left to chance: docker, the network or the machine's load may be its "
      + "cause: find which."
    : "So a step's end is left to chance, the machine's load or another run beside it: find which from the "
      + "output, and mend the test or what it waits for."
  let nothingToMend =
    run.failures.allSatisfy(\.stopped.isOfAnothersCrash)
    ? "Nothing of it is to be mended: UI tests failed as another repository's test program crashed on the Mac while they "
      + "ran, which the lines of their steps name." : nil
  // what a step did in the first run is no chance, whether the steps passed since or a pass was found
  let didAtTheEnd = run.failures.first?.run.didAtTheEnd
  let ofTheFirstRun =
    didAtTheEnd.map { whatAStepDid($0, saidIn: "what the first run printed, \(output),") }
    ?? teller.inPlaceOfAMend ?? nothingToMend ?? chance
  let what: String
  let wanted: String
  switch run.end {
  case .passed, .notForThisSystem: return ""
  case .passedAtTheSecondRun:
    what =
      didAtTheEnd == nil
      ? "\(failed), and the same files passed when \(namesNoStep ? "every step" : "those steps") ran once more"
      : "\(failed), and every step passed when it ran once more"
    wanted = "\(ofTheFirstRun) \(noNoteOfAPass)"
  case .foundAPass:
    let whose = run.failures[0].whosePass
    what = "\(failed), and nothing ran once more, as \(whose)"
    wanted =
      "\(ofTheFirstRun) This run gives the commit no note of a pass, which a release of it needs: where "
      + "it has none by now, one-gate test --all --note in this clone notes the pass recorded"
  case .failed:
    what = failed
    let mend =
      "Mend it before new work: "
      + (namesNoStep
        ? "what it printed last, \(output), says what to mend, and one-gate test may pass all the same, as one-gate test --all "
          + "alone asks for some of it. "
        : run.failures.last?.stopped.needsARunOfAll == true
          ? "one-gate test --all alone is sure to show it again, as a step failed for a file it ships or left a folder that "
            + "cannot be removed, which its lines name. "
          : "one-gate test runs those steps until they pass. \(whereATryRunsOnLinux)")
      + "Once the mend is on main, \(teller.onceMended). A mend that makes no commit, of a file "
      + "git ignores or of the machine, is not seen by it: one-gate test --all --note shows whether main passes then."
    wanted = teller.inPlaceOfAMend ?? nothingToMend.map { "\($0) \(noNoteOfAPass)" } ?? mend
  }
  let told = ["\(teller.run) did not pass: \(what).", wanted, teller.also]
  let files = lineOfTheFiles(run.logs)
  let printed = printedLast(run.failures, each: isReadFromItsEnd)
  return
    (isReadFromItsEnd
    ? printed + told + [commits(), files] : told + [files, commits()] + printed)
    .joined(separator: "\n")
}

/// What a mend of a step goes by on Linux, where a run by hand of the steps that failed is not made as the tries were; ""
/// on macOS, where it is.
private let whereATryRunsOnLinux =
  GateSystem.current == .linux
  ? "It runs them on the machine itself, and each try of a whole gate runs in a container of \(containerFile): where they "
    + "pass by it, they need what the machine has and that file does not install, which one-gate test --all alone shows "
    + "again. " : ""

/// What is to be mended of a run whose steps each passed and did `why`; `output` is where the reader finds its lines, which
/// name the file or the folder.
private func whatAStepDid(_ why: StopAfterTheParts, saidIn output: String) -> String {
  switch why {
  case .filesChanged:
    "A step writes files of the checkout, which \(output) names, and a run in which it does is given no pass: it is to "
      + "write them elsewhere, as in the folder {folder} of its command, or git is to ignore them."
  case .shippedFilesChanged:
    "A part wrote or deleted a file that a step before it ships, which \(output) names, and a run in which it does is "
      + "given no pass: it is to leave that file as it is and write elsewhere, as in the folder {folder} of its command."
  case .folderLeft:
    "A step left a folder that cannot be removed, which \(output) names, and a run in which it does is given no pass: it "
      + "is to end what it started there and give back each right to a folder it took away, before it ends."
  }
}

/// How many commits a message names, the newest.
private let commitsNamed = 30

/// The commits of `clone` from the one that passed last to `tip`, which are those a failure may come from; `none` is
/// said where no such pass is known.
package func commitsSaid(since passed: String?, to tip: String, in clone: String, none: String)
  -> String
{
  guard let passed else { return none }
  let commits = "\(passed)..\(tip)"
  let list: String
  do {
    // one more than are named tells that there are older ones
    var lines = try answer(
      git(["log", "--format=%h %s", "-n", "\(commitsNamed + 1)", commits]), in: clone
    ).split(separator: "\n")
    if lines.count > commitsNamed {
      lines[commitsNamed] =
        "(older ones are left out, as \(commitsNamed) are named at the most: git log --oneline \(commits) in \(clone) lists them all)"
    }
    list = lines.joined(separator: "\n")
  } catch {
    // nothing is thrown, as the failure that is told would be lost with it. A commit main left behind may be gone from the
    // clone
    list =
      isInterrupted
      ? "a signal ended one-gate before git had listed them: git log --oneline \(commits) in \(clone) lists them"
      : "git cannot list them: \(error)"
  }
  return "Commits since the last full pass, \(passed.prefix(12)), the newest first:\n\(list)"
}
