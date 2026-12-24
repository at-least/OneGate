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

  /// Whose crash failed tests of a run of xcodebuild that failed, by the reports macOS wrote since it began, and by its
  /// log of a crash that has none; nil where the record names no such crash. `alsoFailed` says each thing that is wrong with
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
    let told: CrashesTold
    do {
      told = try crashesTold(of: processes, in: run, asking: questions, say: say)
    } catch let refused as Refused {
      try refuseIfInterrupted()
      return beside("\(whatFailed): \(refused)")
    }
    let reports: [CrashNotOfTheBuild]
    let noRoom: String?
    /// The crashes that macOS's log tells of with no report, each of no process of these tests.
    var withNoReport: [CrashInTheLog]
    let theLogWasRead: Bool
    switch told {
    case .ownByTheReports(let own):
      return beside(
        "\(whatFailed): it was a crash of what this run built, to be mended by the stack in macOS's report: "
          + own.map(\.report.path).joined(separator: ", "))
    case .ownByTheLog(let said):
      return beside("\(whatFailed): it was a crash of a process that ran these tests: \(said)")
    case .others(let ofTheReports, let ofTheLog, let noRoomIsSaid):
      (reports, withNoReport, noRoom) = (ofTheReports, ofTheLog ?? [], noRoomIsSaid)
      theLogWasRead = ofTheLog != nil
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
    withNoReport.removeAll { $0.began < start }
    var whose: [String] = []
    // those that have a report first, as that tells the function too, which the log does not
    var crashesWithNone: [(test: String, crash: CrashNamedByXCTest)] = []
    for (test, crash) in crashes {
      guard let its = left.firstIndex(where: { $0.tells(of: crash) }) else {
        crashesWithNone.append((test, crash))
        continue
      }
      let other = left.remove(at: its)
      whose.append(
        "it held \(other.programs.joined(separator: ", ")) (\(other.report.path)), which this run did not build"
      )
    }
    for (test, crash) in crashesWithNone {
      guard let its = withNoReport.firstIndex(where: { $0.process == crash.process }) else {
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
      whose.append(
        "macOS's log tells of \(withNoReport.remove(at: its).said), and that process ran none of these tests"
      )
    }
    // each failure has its crash, so none of them is one there was no room for, and the log, where it was read, tells of all
    if let noRoom, !theLogWasRead {
      say(
        "whether another process crashed as these tests ran may not have been reported: \(noRoom)")
    }
    let itWasAnothers = "\(whatFailed): \(whose.joined(separator: ", and "))"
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

/// The crashes since a run's tests began, as macOS's reports and its log tell them.
private enum CrashesTold {
  /// Of what the run built.
  case ownByTheReports([CrashOfTheBuild])
  /// Of a process that ran its tests, with no report, and what is said of it.
  case ownByTheLog(String)
  /// Of others alone: the reports, the crashes the log tells of with none, nil where it was not read, and what is said
  /// where the folder has no room for one more report.
  case others(reports: [CrashNotOfTheBuild], withNoReport: [CrashInTheLog]?, noRoom: String?)
}

/// What tells of the crashes of `processes` since the tests of `run` began: of the reports and the log those of what the run
/// built, and where there is none, those of `processes`. It throws a refusal that begins with
/// `CrashReport.whoseIsNotKnown` where they do not tell of each crash, or not whether it was of this run.
private func crashesTold(
  of processes: [String], in run: EndedRunOfTests, asking questions: QuestionsAfterXcodesTests,
  say: (String) -> Void
) throws -> CrashesTold {
  let folder = questions.reports
  var paths: [String] = []
  func notKnown(as why: String, noRoom: String = "") -> Refused {
    Refused(
      "\(CrashReport.whoseIsNotKnown), as \(why)\(named(paths, of: processes))"
        + (noRoom.isEmpty ? "" : "; \(noRoom)"))
  }
  func cannotBeRead(_ error: any Error) -> Refused {
    notKnown(as: "macOS's reports of crashes in \(folder) cannot be read: \(error)")
  }
  let then: CrashReportsHeld
  do { then = try run.before.get() } catch { throw cannotBeRead(error) }
  let (log, notWhole) = try run.crashesInTheLog(since: then, asking: questions, say: say)
  let now: CrashReportsHeld
  // after the log, so that each report it tells of is there
  do { now = try CrashReportsHeld(in: folder) } catch { throw cannotBeRead(error) }
  let written = now.written(since: then)
  paths = written.filter { path in processes.contains { isReport(path, ofA: $0) } }
  // a process of these tests may have crashed beside those that failed them
  let ofTheTests = OneGateSteps.processes(ofTheTestsBuiltIn: run.build.derivedData)
  let mayHaveCrashed = Set(processes).union(ofTheTests).sorted()
  let withNoReport =
    log?.withNoReport(of: mayHaveCrashed, since: then.taken, in: now) ?? []
  // a crash that the log tells of is judged by its number, or has its report
  let renewed = mayHaveCrashed.filter { !(log?.tells(ofA: $0) ?? false) }
    .flatMap { now.renewed(ofA: $0, since: then) }
  var own: [CrashOfTheBuild] = []
  var others: [CrashNotOfTheBuild] = []
  var mayBeOwn: String?
  var programs: Set<String> = []
  do {
    if !(written + renewed).isEmpty || !withNoReport.isEmpty {
      let built = try ProgramsBuilt(of: run.build)
      (own, others) = try crashes(
        toldBy: written, since: then.taken, of: built, runBy: mayHaveCrashed, say: say)
      mayBeOwn = whyOneMayBeOfTheTests(among: renewed, of: built)
      programs = built.names.union(ofTheTests).subtracting([xcodesTestProgram])
    }
  } catch {
    try refuseIfInterrupted()
    throw notKnown(as: "\(error)")
  }
  let noRoom = mayHaveCrashed.compactMap { now.saidOfNoRoom(for: $0) }
    .joined(separator: "; ")
  if !own.isEmpty { return .ownByTheReports(own) }
  if !withNoReport.isEmpty {
    let numbers = try NumbersOfTheTests(asking: run.numbers)
    let whose = withNoReport.map { ($0, numbers.whose($0, beside: programs)) }
    if let ofTheTests = whose.first(where: { $0.1 == .theTests })?.0 {
      return .ownByTheLog(
        "macOS's log tells of \(ofTheTests.said), and these tests ran in \(numbers.said) (\(numbers.saidOfTheTime))"
          + (noRoom.isEmpty ? "" : "; \(noRoom)"))
    }
    for case (let crash, .notKnown(let why)) in whose {
      throw notKnown(
        as: "macOS's log tells of \(crash.said), and \(why) (\(numbers.saidOfTheTime))",
        noRoom: noRoom)
    }
    say(
      "macOS's log tells of \(withNoReport.map(\.said).joined(separator: " and of ")): none was of these tests, which ran "
        + "in \(numbers.said) (\(numbers.saidOfTheTime))")
  }
  if let mayBeOwn { throw notKnown(as: "macOS \(mayBeOwn)", noRoom: noRoom) }
  if let notWhole { throw notKnown(as: notWhole, noRoom: noRoom) }
  return .others(
    reports: others.filter { paths.contains($0.report.path) },
    withNoReport: log == nil ? nil : withNoReport, noRoom: noRoom.isEmpty ? nil : noRoom)
}
