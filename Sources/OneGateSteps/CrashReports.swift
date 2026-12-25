import Foundation

/// The program macOS starts to write the report of a crash, and only for as long as it writes it.
private let reportWriter = "ReportCrashService"

/// The reports of processes of one name that macOS keeps in a user's folder, whatever their days, as read on macOS
/// 27.3.1 in what writes them and seen by writing some with it to a folder of a test's own.
/// (/Library/Logs/DiagnosticReports, which is not looked at, was seen to hold more of one name.) Files in the folder
/// Retired there count for nothing. Removing one makes room once the Mac has been restarted, and not at once: a crash
/// reporter that runs since before was seen to go on counting the files that were removed. Of a crash past them:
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
  /// Whether OneGate itself runs in a sandbox, by which it is told why an exit test was not run: nil where that is not known.
  let isInASandbox: Bool?

  static let ofThisMachine = QuestionsAfterXcodesTests(
    reports: "\(NSHomeDirectory())/Library/Logs/DiagnosticReports",
    secondsForTheRecord: programBound, secondsForAnAnswer: 60, secondsForAReport: 60,
    isInASandbox: OneGateSteps.isInASandbox())
}

/// The reports macOS wrote since `before` of a crash of a process that had something loaded of `build`. A process
/// that crashes as it exits, after its last test, is told by its report alone: xcodebuild ends with 0, and neither
/// its lines nor its result bundle name the crash, as was seen with Xcode 27.2 on macOS 27.3.1 on 2026-12-24 and is
/// held by no test, since the crash of a process named xctest fails whatever UI test runs on the Mac at that time.
/// `say` is told where the reports may not be whole. It throws where there are reports and it is not known whose they
/// are, and where macOS had a crash of a process of the tests' name and may have written no report of it. A folder
/// that is full is said and no more, as that alone tells of no crash: refused for it, every commit would fail on that
/// Mac until somebody emptied the folder.
///
/// None of them is of an exit test that crashes as it is to. Swift Testing takes the port away from its child by which a
/// process asks for a report, and macOS wrote the one of such a crash to /Library/Logs/DiagnosticReports, as was seen with
/// Xcode 27.2 on macOS 27.3.1 of a program that Swift Testing ran; that the child XCTest starts does the same was read in
/// XCTest's symbols alone.
func reportsOfCrashes(
  in build: BuildForTests, since before: Result<CrashReportsHeld, any Error>,
  asking questions: QuestionsAfterXcodesTests,
  say: (String) -> Void
) throws -> [CrashOfTheBuild] {
  if let notWhole = try whatKeepsTheReportsFromBeingWhole(questions) {
    say(
      "\(notWhole): whether a process of these tests crashed as it exited after the last report is not known, and the "
        + "reports that are there are read")
  }
  let folder = questions.reports
  let processes = processes(ofTheTestsBuiltIn: build.derivedData)
  let now: CrashReportsHeld
  let then: CrashReportsHeld
  do {
    then = try before.get()
    now = try CrashReportsHeld(in: folder)
  } catch {
    throw Refused(
      "whether a process that held them crashed as it exited is not known, as macOS's reports of crashes in "
        + "\(folder) cannot be read: \(error)")
  }
  let written = now.written(since: then)
  let told = written + processes.flatMap { now.renewed(ofA: $0, since: then) }
  let built: ProgramsBuilt?
  do {
    built = try told.isEmpty ? nil : ProgramsBuilt(of: build)
    let own = try built.map {
      try crashes(toldBy: written, of: $0, runBy: processes, say: say).own
    }
    if let own, !own.isEmpty { return own }
  } catch {
    try refuseIfInterrupted()
    throw Refused(
      "a process that held them may have crashed as it exited: macOS wrote reports of crashes since they began, or "
        + "dated old ones anew, and \(error)\nread whether one of the reports is of these tests, and where none is, "
        + "run it again: \(told.joined(separator: ", "))")
  }
  for process in processes {
    let noRoom = now.saidOfNoRoom(for: process, since: then)
    let renewed = now.renewed(ofA: process, since: then)
    if let why = built.flatMap({ whyOneMayBeOfTheTests(among: renewed, of: $0) }) {
      throw Refused(
        "a process that held them may have crashed as it exited: since they began macOS had a crash of a process named "
          + "\(process), and it \(why)\nmake room for its next report, and run it again"
          + (noRoom.map { ": \($0)" } ?? ""))
    }
    if let noRoom {
      say(
        "whether a process of these tests crashed as it exited is not known, as its report may not have been written: "
          + noRoom)
    }
  }
  return []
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

/// The crashes that the files `reports` tell of, `own` those of a process that had something loaded of `built`, whatever its
/// name was: it is the app where one holds the tests, and it may be a tool of theirs. It throws why that is not known of
/// one that macOS named for a process of `processes` or for a program built. `say` is told of any other that cannot be
/// read, as each crash on the Mac leaves one and no run is to be refused for it.
func crashes(
  toldBy reports: [String], of built: ProgramsBuilt, runBy processes: [String],
  say: (String) -> Void
) throws -> (own: [CrashOfTheBuild], others: [CrashNotOfTheBuild]) {
  let read = try reports.compactMap { path in
    do { return try CrashReport(readFrom: path) } catch {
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

/// Waits while macOS writes the report of a crash, and answers why one may be missing from their folder all the same: it
/// was still being written, or the question had no answer, as on a busy Mac. That says nothing of the tests.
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
  private var dates: [String: Date] = [:]

  init(in folder: String) throws {
    self.folder = folder
    let files = FileManager.default
    guard files.fileExists(atPath: folder) else { return }
    for name in try files.contentsOfDirectory(atPath: folder) where name.hasSuffix(".ips") {
      let path = "\(folder)/\(name)"
      // one may be put away meanwhile
      dates[path] = try? files.attributesOfItem(atPath: path)[.modificationDate] as? Date
    }
  }

  /// Those that were not there at `before`. The time of a crash tells less, as its report is written some time after it.
  func written(since before: CrashReportsHeld) -> [String] {
    dates.keys.filter { before.dates[$0] == nil }.sorted()
  }

  /// Those of `process` that were there at `before` and that macOS dated anew since, as a crash came for which it had no room
  /// (`reportsMacOSKeeps`): so none where fewer stood there than it keeps, where something else dated them.
  func renewed(ofA process: String, since before: CrashReportsHeld) -> [String] {
    let written = written(since: before).count { isReport($0, ofA: process) }
    guard before.of(process).count + written >= reportsMacOSKeeps else { return [] }
    return of(process).filter { path in
      before.dates[path].map { $0 < dates[path] ?? .distantPast } ?? false
    }
  }

  /// What is said of a folder that has no room for a report of `process`, with the command that makes some; nil where there
  /// is room. That takes the oldest away, one of them being enough for one report, and none that bears a date since
  /// `before`, which may be what tells of a crash of the run's time.
  func saidOfNoRoom(for process: String, since before: CrashReportsHeld) -> String? {
    let all = of(process)
    if all.count < reportsMacOSKeeps { return nil }
    let old = all.filter { before.dates[$0] != nil && before.dates[$0] == dates[$0] }
      .sorted { (dates[$0] ?? .distantPast, $0) < (dates[$1] ?? .distantPast, $1) }
      .prefix(all.count - reportsMacOSKeeps + reportsRoomIsMadeFor)
    return
      "\(folder) holds \(all.count) reports of crashes of \(process), and macOS keeps \(reportsMacOSKeeps) of one name"
      + (old.isEmpty
        ? ", all written since the run began: once they are read, take some away"
        : "; this makes room for more once this Mac has been restarted, by the oldest: \(typedInAShell(["rm"] + old))")
  }

  private func of(_ process: String) -> [String] {
    dates.keys.filter { isReport($0, ofA: process) }.sorted()
  }
}

/// How many reports the command has room for that takes the oldest away.
private let reportsRoomIsMadeFor = 3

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

/// The names of the processes that run the test bundles built in `derivedData`, by which macOS names their reports: of a
/// bundle inside an app that app's program, which hosts its tests or runs its UI tests, and Xcode's xctest of any other.
func processes(ofTheTestsBuiltIn derivedData: String) -> [String] {
  let products = "\(derivedData)/Build/Products"
  return Set(
    bundlesOfTests(in: products).map { bundle in
      guard let app = bundle.range(of: ".app/", options: .backwards) else { return "xctest" }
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
