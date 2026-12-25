import Foundation

/// What XCTest fails a UI test by as a process of a test program's name crashes on the Mac while it runs, whichever
/// repository's: the one text of that failure, as was read in a result bundle of Xcode 27.2 on macOS 27.3.1.
struct CrashNamedByXCTest: Equatable {
  let process: String
  /// The function the process stood in, nil where XCTest names none.
  let symbol: String?

  init?(_ failure: String) {
    guard let named = failure.wholeMatch(of: /Critical process (.+?) crashed(?: in (.+))?/) else {
      return nil
    }
    process = String(named.output.1)
    symbol = named.output.2.map(String.init)
  }
}

/// Whose crash failed tests of a run by XCTest's word alone, each with what is said of it.
enum CrashThatFailedTests: Equatable {
  /// Of a program this run did not build, and it is all that failed: nothing of the repository is to be mended.
  case ofAnother(String)
  /// Of this run's own tests, or nothing tells whose, or a test failed for another reason too: the step's failure stays.
  case besideTheFailure(String)
}

extension XcodeTestsRan {
  /// The tests that did not pass and do not say of themselves that they fail.
  var failed: [String] {
    ends.filter { !endsOfNoFailure.contains($0.value) }.keys.sorted()
  }

  /// Each crash that failed a test, by the test.
  private var crashes: [(test: String, crash: CrashNamedByXCTest)] {
    failed.flatMap { test in
      (failures[test] ?? []).compactMap(CrashNamedByXCTest.init).map { (test, $0) }
    }
  }

  /// What failed the tests that failed for more than such a crash, a line for each.
  private var failuresForAnotherReason: [String] {
    failed.flatMap { test in
      let texts = failures[test] ?? []
      if texts.isEmpty { return ["\(test): \(ends[test] ?? "")"] }
      return texts.filter { CrashNamedByXCTest($0) == nil }.map { "\(test): \($0)" }
    }
  }

  /// Whose crash failed tests of a run of xcodebuild that failed, by the reports macOS wrote since it began; nil
  /// where the record names no such crash. Its log tells of a crash that has none, and never that it was another's, as
  /// nobody has seen what the record of a run of UI tests names. `alsoFailed` says each thing that is wrong with
  /// the run but what its tests came to: it and each failure of a test for another reason are named beside the crash, as
  /// each is to be mended. `began` tells when the tests did: xcodebuild may wait for its turn after `run.before`, and a crash of that time failed none of them.
  func crashThatFailedTests(
    of run: EndedRunOfTests, alsoFailed: [String], began: () throws -> Date,
    asking questions: QuestionsAfterXcodesTests, say: (String) -> Void
  ) throws -> CrashThatFailedTests? {
    let crashes = crashes
    if crashes.isEmpty { return nil }
    let processes = Set(crashes.map(\.crash.process)).sorted()
    let tests = Set(crashes.map(\.test)).sorted().joined(separator: ", ")
    let whatFailed =
      "\(tests) failed as \(processes.joined(separator: " and ")) crashed while a test ran, which XCTest fails each UI test "
      + "for, whichever repository's tests the process held"
    let otherFailures = alsoFailed + failuresOfNoTest + failuresForAnotherReason
    func beside(_ said: String) -> CrashThatFailedTests {
      .besideTheFailure(
        said
          + (otherFailures.isEmpty
            ? ""
            : "\nwhat failed for another reason than that crash:\n\(otherFailures.joined(separator: "\n"))")
      )
    }
    let own: [CrashOfTheBuild]
    let reports: [CrashNotOfTheBuild]
    let noRoom: String?
    let theLogWasRead: Bool
    do {
      (own, reports, noRoom, theLogWasRead) = try reportsOfTheCrashes(
        of: processes, in: run, asking: questions, say: say)
    } catch let refused as Refused {
      try refuseIfInterrupted()
      return beside("\(whatFailed): \(refused)")
    }
    if !own.isEmpty {
      return beside(
        "\(whatFailed): it was a crash of what this run built, to be mended by the stack in macOS's report: "
          + own.map(\.report.path).joined(separator: ", "))
    }
    let start: Date
    do { start = try began() } catch {
      try refuseIfInterrupted()
      return beside(
        "\(whatFailed): \(CrashReport.whoseIsNotKnown), as it is not known when the tests began, and a crash before that "
          + "failed none of them: \(error)\(named(reports.map(\.report.path), of: processes))")
    }
    let paths = reports.map(\.report.path)
    var left = reports.filter { $0.report.captured.map { $0 >= start } ?? false }
    let early = paths.filter { path in !left.contains { $0.report.path == path } }
    var others: [CrashNotOfTheBuild] = []
    for (test, crash) in crashes {
      guard let its = left.firstIndex(where: { $0.tells(of: crash) }) else {
        return beside(
          "\(whatFailed): \(CrashReport.whoseIsNotKnown), as no report of its own tells of the crash of \(crash.process)"
            + "\(crash.symbol.map { " in \($0)" } ?? "") that failed \(test)\(named(paths, of: processes))"
            + (early.isEmpty
              ? ""
              : "; those that tell of no crash since the tests began, at \(start.formatted(.iso8601)): "
                + early.joined(separator: ", "))
            + (noRoom.map { "; \($0)" } ?? "")
        )
      }
      others.append(left.remove(at: its))
    }
    // each failure has its report, so none of them is one there was no room for, and the log, where it was read, tells of
    // none beside them
    if let noRoom, !theLogWasRead {
      say(
        "whether another process crashed as these tests ran may not have been reported: \(noRoom)")
    }
    let whose = others.map { "\($0.programs.joined(separator: ", ")) (\($0.report.path))" }
      .joined(separator: " and ")
    let itWasAnothers = "\(whatFailed): it held \(whose), which this run did not build"
    return otherFailures.isEmpty
      ? .ofAnother(itWasAnothers) : beside("beside that, \(itWasAnothers)")
  }
}

/// The end of a sentence that names the reports there are of `processes`.
private func named(_ paths: [String], of processes: [String]) -> String {
  paths.isEmpty
    ? "; macOS wrote none of a process named \(processes.joined(separator: " or ")) since the run began"
    : "; those written since the run began: \(paths.joined(separator: ", "))"
}

/// Of the reports macOS wrote since the tests of `run` began, those of what it built, and where there is none, those of
/// `processes`, with what is said where the folder has no room for one more of theirs. It throws a refusal that begins
/// with `CrashReport.whoseIsNotKnown` where they do not tell of each crash, or not whether it was of this run: so where
/// the log tells of one that has none.
private func reportsOfTheCrashes(
  of processes: [String], in run: EndedRunOfTests, asking questions: QuestionsAfterXcodesTests,
  say: (String) -> Void
) throws -> (
  own: [CrashOfTheBuild], reports: [CrashNotOfTheBuild], noRoom: String?, theLogWasRead: Bool
) {
  var paths: [String] = []
  func notKnown(as why: String, noRoom: String = "") -> Refused {
    Refused(
      "\(CrashReport.whoseIsNotKnown), as \(why)\(named(paths, of: processes))"
        + (noRoom.isEmpty ? "" : "; \(noRoom)"))
  }
  let since: CrashesSinceTheTests
  do { since = try CrashesSinceTheTests(of: run, asking: questions, say: say) } catch {
    try refuseIfInterrupted()
    throw notKnown(as: "\(error)")
  }
  paths = since.written.filter { path in processes.contains { isReport(path, ofA: $0) } }
  // a process of these tests may have crashed beside those that failed them
  let mayHaveCrashed = Set(processes).union(
    OneGateSteps.processes(ofTheTestsBuiltIn: run.build.derivedData))
  let noRoom = mayHaveCrashed.sorted().compactMap(since.now.saidOfNoRoom).joined(separator: "; ")
  var own: [CrashOfTheBuild] = []
  var others: [CrashNotOfTheBuild] = []
  var names = mayHaveCrashed
  var old: (path: String, what: String)?
  do {
    if since.asksWhatWasBuilt {
      let built = try ProgramsBuilt(of: run.build)
      (own, others) = try crashes(
        toldBy: since.written, since: since.then.taken, of: built,
        runBy: mayHaveCrashed.sorted(), say: say)
      names.formUnion(built.names)
      old = whatMayBeOfTheTests(
        among: since.datedAnew(of: names).filter { $0.crash == nil }.map(\.path), of: built)
    }
  } catch {
    try refuseIfInterrupted()
    throw notKnown(as: "\(error)")
  }
  if !own.isEmpty { return (own, [], nil, false) }
  since.sayWhichArePassedOver(otherThan: names, say: say)
  let withNoReport = since.withNoReport(of: names)
  if !withNoReport.isEmpty {
    throw notKnown(
      as: "macOS's log tells of \(withNoReport.map(\.said).joined(separator: " and of "))",
      noRoom: noRoom)
  }
  if let old { throw notKnown(as: "macOS \(mayHaveWrittenNone(old))", noRoom: noRoom) }
  if let notWhole = since.notWhole { throw notKnown(as: notWhole, noRoom: noRoom) }
  return (
    [], others.filter { paths.contains($0.report.path) }, noRoom.isEmpty ? nil : noRoom,
    since.log != nil
  )
}
