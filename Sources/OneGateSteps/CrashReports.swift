import Foundation

/// The program macOS starts to write the report of a crash, and only for as long as it writes it.
let reportWriter = "ReportCrashService"

/// The reports of processes of one name that macOS keeps in a user's folder, whatever their days, as read on macOS
/// 27.3.1 in what writes them (OSAnalytics.framework, which the system's osanalyticshelper calls) and seen by having it
/// count files in a folder of a test's own. (/Library/Logs/DiagnosticReports, which is not looked at, was seen to hold
/// more of one name.) Files in the folder Retired there count for nothing.
///
/// macOS holds the count in the memory of osanalyticshelper, one process that runs for days, and a file that somebody
/// deletes goes on counting: 25 were counted where 15 files stood, and where none did. It counts the files again as that
/// process starts, so as the Mac does, and where one single file is gone, the first that it met as it counted last, whose
/// name it writes to its log as private. Nobody can tell that file, which may be of another name, so deleting some makes
/// room for certain only once the Mac was started anew, and fewer files than these do not tell that there is room.
///
/// Of a crash past them:
/// - where the same crash is among those kept, it writes nothing, and dates one of these anew;
/// - where another crash is there more than once, it deletes the oldest report of that one, dates another of it anew, and
///   writes the new report;
/// - where all those kept are of different crashes, it writes nothing and dates nothing anew.
let reportsMacOSKeeps = 25

/// What a run of `xcodebuild-test` asks the machine once its tests have ended, and for how long: this machine's, or a
/// test's own.
package struct QuestionsAfterXcodesTests: Sendable {
  /// The folder macOS writes the reports of crashes in.
  let reports: String
  /// The seconds xcresulttool is given to print the run's record.
  let secondsForTheRecord: Int
  /// The seconds each program is given that is asked of a crash.
  let secondsForAnAnswer: Int
  /// The seconds a report being written is waited for.
  let secondsForAReport: Int
  /// The seconds after the end of the tests before which macOS's log is not asked (`crashesInTheLog`).
  let secondsUntilTheLog: Int
  /// The folder macOS keeps its log in.
  let filesOfTheLog: String
  /// The user whose processes the tests are.
  let user: UInt32

  package static let ofThisMachine = QuestionsAfterXcodesTests(
    reports: "\(NSHomeDirectory())/Library/Logs/DiagnosticReports",
    secondsForTheRecord: programBound, secondsForAnAnswer: 60, secondsForAReport: 60,
    secondsUntilTheLog: 1, filesOfTheLog: "/var/db/diagnostics", user: getuid())
}

/// A run of xcodebuild's tests that has ended, of which it is asked whether a process crashed.
struct EndedRunOfTests {
  let build: BuildForTests
  /// macOS's reports as the tests began.
  let before: Result<CrashReportsHeld, any Error>
  let end: ContinuousClock.Instant
  /// Asks the run's record for the numbers of the processes that ran the tests, which takes seconds and room on the disk.
  let numbers: () throws -> Set<Int32>

  /// What macOS's log tells of crashes since `then`, nil where it cannot be read, which `say` is told: the reports alone
  /// tell of them then. With it why a report may be missing from their folder though its crash is not told either.
  func crashesInTheLog(
    since then: CrashReportsHeld, asking questions: QuestionsAfterXcodesTests,
    say: (String) -> Void
  ) throws -> (log: CrashesInTheLog?, notWhole: String?) {
    let log: CrashesInTheLog
    let began = ContinuousClock.now
    do {
      // and of those before it whose report may have come since, by which an old one that was dated anew for such a crash is
      // told to be of none of these tests
      log = try OneGateSteps.crashesInTheLog(
        since: then.taken.addingTimeInterval(-Double(questions.secondsForAReport)), tests: end,
        asking: questions)
    } catch {
      try refuseIfInterrupted()
      say(
        "macOS's log cannot be read for the crashes since these tests began, so its reports alone tell of them, and one "
          + "that it saved no report of may be missed: \(onOneLineWithoutKeys("\(error)"))")
      return (nil, try whatKeepsTheReportsFromBeingWhole(questions))
    }
    say(
      "macOS's log was read for the crashes of this user's processes since these tests began, in "
        + "\(seconds(since: began))s, and tells of \(log.ended.count { $0.began >= then.taken })")
    if log.underWay.isEmpty { return (log, nil) }
    let numbers = log.underWay.map(String.init).joined(separator: ", ")
    return (
      log,
      "macOS was still writing the report of a crash after \(questions.secondsForAReport) s, by its log of process "
        + numbers
    )
  }
}

/// The reports macOS wrote since `before` of a crash of a process that had something loaded of `build`. A process
/// that crashes as it exits, after its last test, is told by its report alone: xcodebuild ends with 0, and neither
/// its lines nor its result bundle name the crash, as was seen with Xcode 27.2 on macOS 27.3.1 on 2026-12-24 and is
/// held by no test, since the crash of a process named xctest fails whatever UI test runs on the Mac at that time.
/// Of a crash that macOS saved no report of its log tells, and whose it was by the number of the process.
/// `say` is told where the reports may not be whole. It throws where there are reports and it is not known whose they
/// are, and where macOS had a crash of a process of the tests' name with no report that was of these tests or may have
/// been. Where the log cannot be read, a folder that is full is said and no more, as that alone tells of no crash:
/// refused for it, every commit would fail on that Mac until somebody emptied the folder.
///
/// None of them is of an exit test that crashes as it is to. Swift Testing takes the port away from its child by which a
/// process asks for a report, and macOS wrote the one of such a crash to /Library/Logs/DiagnosticReports, as was seen with
/// Xcode 27.2 on macOS 27.3.1 of a program that Swift Testing ran; that the child XCTest starts does the same was read in
/// XCTest's symbols alone. Nor does the log tell of one here: root's ReportCrashService writes that, whose lines are left out.
func reportsOfCrashes(
  in run: EndedRunOfTests, asking questions: QuestionsAfterXcodesTests, say: (String) -> Void
) throws -> [CrashOfTheBuild] {
  let folder = questions.reports
  let processes = processes(ofTheTestsBuiltIn: run.build.derivedData)
  func cannotBeRead(_ error: any Error) -> Refused {
    Refused(
      "whether a process that held them crashed as it exited is not known, as macOS's reports of crashes in "
        + "\(folder) cannot be read: \(error)")
  }
  let then: CrashReportsHeld
  do { then = try run.before.get() } catch { throw cannotBeRead(error) }
  let (log, notWhole) = try run.crashesInTheLog(since: then, asking: questions, say: say)
  if let notWhole {
    say(
      "\(notWhole): whether a process of these tests crashed as it exited after the last report is not known, and the "
        + "reports that are there are read")
  }
  let now: CrashReportsHeld
  // after the log, so that each report it tells of is there
  do { now = try CrashReportsHeld(in: folder) } catch { throw cannotBeRead(error) }
  let written = now.written(since: then)
  let withNoReport = log?.withNoReport(of: processes, since: then.taken, in: now) ?? []
  let told = written + processes.flatMap { now.renewed(ofA: $0, since: then) }
  let built: ProgramsBuilt?
  do {
    built = try told.isEmpty && withNoReport.isEmpty ? nil : ProgramsBuilt(of: run.build)
    let own = try built.map {
      try crashes(toldBy: written, since: then.taken, of: $0, runBy: processes, say: say).own
    }
    if let own, !own.isEmpty { return own }
  } catch {
    try refuseIfInterrupted()
    if told.isEmpty {
      throw Refused(
        "a process that held them may have crashed as it exited: macOS's log tells of "
          + "\(withNoReport.map(\.said).joined(separator: " and of ")), and \(error)\nrun it again")
    }
    throw Refused(
      "a process that held them may have crashed as it exited: macOS wrote reports of crashes since they began, or "
        + "dated old ones anew, and \(error)\nread whether one of the reports is of these tests, and where none is, "
        + "run it again: \(told.joined(separator: ", "))")
  }
  if let built, !withNoReport.isEmpty {
    try refuse(
      withNoReport, whereOneMayBeOf: run, built: built, heldBy: processes, now: now, then: then,
      say: say)
  }
  // a crash that the log tells of was judged by its number, or has its report; one it does not tell of is told here alone
  for process in processes where !(log?.tells(ofA: process) ?? false) {
    let noRoom = now.saidOfNoRoom(for: process)
    let renewed = now.renewed(ofA: process, since: then)
    if let why = built.flatMap({ whyOneMayBeOfTheTests(among: renewed, of: $0) }) {
      throw Refused(
        "a process that held them may have crashed as it exited: since they began macOS had a crash of a process named "
          + "\(process), and it \(why)\nthe old report has the stack of that crash: mend it where it is of these tests, and "
          + "run it again where it is not" + (noRoom.map { "; \($0)" } ?? ""))
    }
    // where the log was read it tells that there was no such crash
    if let noRoom, log == nil {
      say(
        "whether a process of these tests crashed as it exited is not known, as its report may not have been written: "
          + noRoom)
    }
  }
  return []
}

/// Throws where one of `crashes`, which macOS's log tells of with no report, was of a process that ran the tests of `run`, by
/// its number, or may have been. Where the numbers do not tell, the old reports macOS dated anew since do, as each is of
/// the same crash as one that has none: it is passed over only where there are as many of them and each is of others,
/// since a run that is started again costs less than a crash that nobody sees. `say` is told of each that is passed over.
private func refuse(
  _ crashes: [CrashInTheLog], whereOneMayBeOf run: EndedRunOfTests, built: ProgramsBuilt,
  heldBy processes: [String], now: CrashReportsHeld, then: CrashReportsHeld, say: (String) -> Void
) throws {
  let numbers = try NumbersOfTheTests(asking: run.numbers)
  let programs = built.names.union(processes).subtracting([xcodesTestProgram])
  let whose = crashes.map { ($0, numbers.whose($0, beside: programs)) }
  func noRoom(for crash: CrashInTheLog) -> String {
    now.saidOfNoRoom(for: crash.process).map { "; \($0)" } ?? ""
  }
  if let own = whose.first(where: { $0.1 == .theTests })?.0 {
    let renewed = now.renewed(ofA: own.process, since: then)
    throw Refused(
      "a process that held them crashed as it exited: macOS's log tells of \(own.said), and these tests ran in "
        + "\(numbers.said) (\(numbers.saidOfTheTime))\nmend what runs then (what atexit was given, a thread that still "
        + "runs)"
        + (renewed.isEmpty
          ? ""
          : "; macOS dated an old report anew since, which has the stack of the same crash: "
            + renewed.joined(separator: ", ")) + noRoom(for: own))
  }
  for (crash, whose) in whose {
    guard case .notKnown(let why) = whose else {
      say(
        "macOS's log tells of \(crash.said): it is passed over as none of theirs, as these tests ran in \(numbers.said) "
          + "(\(numbers.saidOfTheTime))")
      continue
    }
    let renewed = now.renewed(ofA: crash.process, since: then)
    let mayBe = whyOneMayBeOfTheTests(among: renewed, of: built)
    let alike = crashes.count { $0.process == crash.process }
    if mayBe == nil, renewed.count >= alike {
      say(
        "macOS's log tells of \(crash.said): it is passed over, as macOS dated old reports of the same crash anew, which "
          + "name programs of others alone (\(renewed.joined(separator: ", "))), though \(why) "
          + "(\(numbers.saidOfTheTime))")
      continue
    }
    throw Refused(
      "a process that held them may have crashed as it exited: macOS's log tells of \(crash.said), and whose it was is "
        + "not known, as \(why) (\(numbers.saidOfTheTime)), and macOS "
        + (mayBe
          ?? "dated \(renewed.count) old reports of a process of that name anew, by which \(alike) were to be told")
        + "\nrun it again, and mend what runs as these tests' process exits where it comes again\(noRoom(for: crash))"
    )
  }
}

/// A crash of a process that had something loaded of what the run built.
struct CrashOfTheBuild {
  let report: CrashReport
  /// Whether a test bundle was among it: a tool of the tests has none, nor has the app they start.
  let heldTests: Bool
}

/// A crash of a process that had nothing loaded of what the run built.
struct CrashNotOfTheBuild {
  let report: CrashReport
  /// The names of what it had loaded that is neither the system's, a simulator's or Xcode's, by which it was another
  /// repository's. Where there is none nothing tells whose it was: the app that runs UI tests is Xcode's, as are the
  /// libraries it holds, and it may crash before it has loaded the tests, this run's as any other's.
  let programs: [String]

  /// Whether it is `crash`, and another repository's.
  func tells(of crash: CrashNamedByXCTest) -> Bool {
    guard let symbol = crash.symbol else { return false }
    return report.process == crash.process && report.symbols.contains(symbol) && !programs.isEmpty
  }
}

/// The crashes since `start` that the files `reports` tell of, `own` those of a process that had something loaded of `built`, whatever its
/// name was: it is the app where one holds the tests, and it may be a tool of theirs. It throws why that is not known of
/// one that macOS named for a process of `processes` or for a program built. `say` is told of any other that cannot be
/// read, as each crash on the Mac leaves one and no run is to be refused for it, and of one that tells by its own time that
/// the crash was before `start`, whose report came late.
func crashes(
  toldBy reports: [String], since start: Date, of built: ProgramsBuilt, runBy processes: [String],
  say: (String) -> Void
) throws -> (own: [CrashOfTheBuild], others: [CrashNotOfTheBuild]) {
  let read = try reports.compactMap { path -> CrashReport? in
    do {
      let report = try CrashReport(readFrom: path)
      if let captured = report?.captured, captured < start {
        say(
          "macOS's report of a crash before these tests began came since then, and is passed over: \(path)"
        )
        return nil
      }
      return report
    } catch {
      let process = process(ofTheReport: path)
      if let process, processes.contains(process) || built.names.contains(process) { throw error }
      say(
        "macOS wrote a report of a crash since these tests began that is passed over, as it is named for no process of "
          + "theirs and no program of the build: \(error)")
      return nil
    }
  }
  let isOwn = { (report: CrashReport) in report.images.contains(where: built.hold) }
  return (
    read.filter(isOwn).map {
      CrashOfTheBuild(report: $0, heldTests: $0.images.contains(where: built.isOfTheTests))
    },
    read.filter { !isOwn($0) }.map {
      CrashNotOfTheBuild(
        report: $0,
        programs: $0.programs.filter { !built.isXcodes($0) && !mayBeOfASimulatorsRuntime($0) }
          .compactMap(\.name))
    }
  )
}

/// Whether the report names the image as one of another volume, whose name macOS writes as `VOLUME`. So it names each
/// library of the runtime of an iOS simulator (`/Volumes/VOLUME/*/dyld_sim`, UIKitCore), which each process in one has
/// loaded before any test, and whose UUIDs are the runtime's and not the Xcode's. A repository on another volume is named
/// so too: the price is that a crash of its tests may be told as one of which it is not known whose it was. An old report
/// that macOS dated anew is not read by this (`whyOneMayBeOfTheTests`): such a repository's would name no program, and
/// refuse a sound run.
private func mayBeOfASimulatorsRuntime(_ image: CrashReport.Image) -> Bool {
  image.path?.hasPrefix("/Volumes/VOLUME/") == true
}

/// Waits while macOS writes the report of a crash, where its log cannot be read, which tells by itself of a report that is not
/// done (`crashesInTheLog`), and answers why one may be missing from their folder all the same: it was still being written,
/// or the question had no answer, as on a busy Mac. That says nothing of the tests. Nothing is waited for before they begin:
/// a report that comes late names the time of its crash. An old one that macOS dates anew late, for a crash before them,
/// names none, so without the log the run is refused for it, to be run again.
func whatKeepsTheReportsFromBeingWhole(_ questions: QuestionsAfterXcodesTests) throws -> String? {
  // not ps, which on macOS no program in a sandbox may start, as it is setuid root, and which reads more than names
  let words = ["pgrep", "-x", reportWriter]
  func noAnswer(as why: String) throws -> String {
    try refuseIfInterrupted()
    return
      "\(words.joined(separator: " ")), asked whether macOS was still writing the report of a crash, gave no answer "
      + "(\(onOneLineWithoutKeys(why)))"
  }
  let limit = ContinuousClock.now + .seconds(questions.secondsForAReport)
  while true {
    let ended: End
    let text: OutputAndErrors
    do { (ended, text) = try attempt(words, stoppingAfter: questions.secondsForAnAnswer) } catch {
      return try noAnswer(as: "\(error)")
    }
    // what pgrep ends with where it finds none
    if ended == .exited(1) { return nil }
    guard ended == .exited(0) else {
      let text = text.asOneLog
      return try noAnswer(as: "it ended with \(ended)\(text.isEmpty ? "" : ": \(text)")")
    }
    guard ContinuousClock.now < limit else {
      return "macOS was still writing the report of a crash after \(questions.secondsForAReport) s"
    }
    usleep(100_000)
  }
}

/// The reports of crashes a folder of macOS's holds at a time, each with the file's date. A Mac that never wrote one has no
/// such folder.
struct CrashReportsHeld {
  private let folder: String
  /// When they were looked at.
  let taken: Date
  private var dates: [String: Date] = [:]

  init(in folder: String) throws {
    self.folder = folder
    taken = Date()
    let files = FileManager.default
    guard files.fileExists(atPath: folder) else { return }
    for name in try files.contentsOfDirectory(atPath: folder) where name.hasSuffix(".ips") {
      let path = "\(folder)/\(name)"
      // one may be put away meanwhile
      dates[path] = try? files.attributesOfItem(atPath: path)[.modificationDate] as? Date
    }
  }

  /// Those that were not there at `before`: one of an earlier crash may be among them, as a report is written some time after
  /// its crash, and is told by the time it names (`crashes(toldBy:)`).
  func written(since before: CrashReportsHeld) -> [String] {
    dates.keys.filter { before.dates[$0] == nil }.sorted()
  }

  /// Whether the file that macOS's log names `path` stands there, by its name, as the log may name the folder otherwise.
  func holds(_ path: String) -> Bool {
    dates["\(folder)/\((path as NSString).lastPathComponent)"] != nil
  }

  /// Those of `process` that were there at `before` and that macOS dated anew since, as a crash came for which it had no
  /// room, or for which it had to make some. How many stand there tells nothing of that, as macOS counts those deleted
  /// too (`reportsMacOSKeeps`), and nothing else of what writes them dates one anew.
  func renewed(ofA process: String, since before: CrashReportsHeld) -> [String] {
    of(process).filter { path in
      before.dates[path].map { $0 < dates[path] ?? .distantPast } ?? false
    }
  }

  /// What is said of a folder that is known to have no room for a report of `process`, as macOS keeps no more than stand
  /// there. Nil tells of no room, as macOS may count more than stand there. No command is told, as none makes room.
  func saidOfNoRoom(for process: String) -> String? {
    let count = of(process).count
    if count < reportsMacOSKeeps { return nil }
    return
      "\(folder) holds \(count) reports of crashes of \(process), and macOS keeps \(reportsMacOSKeeps) of one name: it has "
      + "room for more once some are deleted and the Mac was started anew after that, as until then it goes on counting "
      + "those deleted"
  }

  private func of(_ process: String) -> [String] {
    dates.keys.filter { isReport($0, ofA: process) }.sorted()
  }
}

/// The end of a sentence that says why a crash that macOS dated an old report anew for may have been of the tests of
/// `built`, with that report: the old one is of the same crash (`reportsMacOSKeeps`), so where each of `renewed`
/// names other programs than these the crash was of others, and this is nil. They and the process, which may be the
/// app that hosts the tests, are told by their names, as an earlier build of the same has other UUIDs. A copy of a
/// library of Xcode's is a program of others here: a process that ran these tests to their end names their bundle
/// beside it.
func whyOneMayBeOfTheTests(
  among renewed: [String], of built: ProgramsBuilt
) -> String? {
  for path in renewed {
    let why: String
    do {
      guard let report = try CrashReport(readFrom: path) else { continue }
      let these = ([report.process] + report.programs.compactMap(\.name))
        .filter(built.names.contains)
      if !report.programs.isEmpty, these.isEmpty { continue }
      why = these.isEmpty ? "names no program" : "names \(these.joined(separator: ", "))"
    } catch { why = "tells nothing, as \(error)" }
    return
      "may have written no report of it, as it dated an old one of the same crash anew, which \(why): \(path)"
  }
  return nil
}

/// The name of the process for whose crash macOS named the file: `xctest-2026-12-24-101500.ips`, a part of the second
/// after that where one of the name was there. Nil of a file it named otherwise.
func process(ofTheReport path: String) -> String? {
  (path as NSString).lastPathComponent
    .wholeMatch(of: /(.+)-\d{4}-\d\d-\d\d-\d{6}(?:\.\d+)?\.ips/).map { String($0.output.1) }
}

func isReport(_ path: String, ofA process: String) -> Bool {
  OneGateSteps.process(ofTheReport: path) == process
}

/// The program of Xcode's that runs each test bundle that no app holds, whichever repository's.
let xcodesTestProgram = "xctest"

/// The names of the processes that run the test bundles built in `derivedData`, by which macOS names their reports: of a
/// bundle inside an app that app's program, which hosts its tests or runs its UI tests, and Xcode's xctest of any other.
func processes(ofTheTestsBuiltIn derivedData: String) -> [String] {
  let products = "\(derivedData)/Build/Products"
  return Set(
    bundlesOfTests(in: products).map { bundle in
      guard let app = bundle.range(of: ".app/", options: .backwards) else {
        return xcodesTestProgram
      }
      let path = String(bundle[..<app.lowerBound])
      return Bundle(path: "\(products)/\(path).app")?.executableURL?.lastPathComponent
        ?? (path as NSString).lastPathComponent
    }
  ).sorted()
}

private func bundlesOfTests(in folder: String) -> [String] {
  let paths = FileManager.default.enumerator(atPath: folder)?.compactMap { $0 as? String } ?? []
  return paths.filter { $0.hasSuffix(".xctest") }
}
