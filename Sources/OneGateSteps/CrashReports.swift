import Foundation

/// The program macOS starts to write the report of a crash, and only for as long as it writes it.
private let reportWriter = "ReportCrashService"

/// The reports of processes of one name that macOS keeps in a user's folder, whatever their days, as read on macOS
/// 27.3.1 in what writes them and seen by writing some with it to a folder of a test's own.
/// (/Library/Logs/DiagnosticReports, which is not looked at, was seen to hold more of one name.) Files in the folder
/// Retired there count for nothing, and removing one makes room at once. Of a crash past them:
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

  static let ofThisMachine = QuestionsAfterXcodesTests(
    reports: "\(NSHomeDirectory())/Library/Logs/DiagnosticReports",
    secondsForTheRecord: programBound, secondsForAnAnswer: 60, secondsForAReport: 60)
}

/// The reports macOS wrote since `before` of a crash of a process that held one of the test bundles built in `derivedData`,
/// by the file of each. A process that crashes as it exits, after its last test, is told by its report alone: xcodebuild ends
/// with 0, and neither its lines nor its result bundle name the crash, as was seen with Xcode 27.2 on macOS 27.3.1 on
/// 2026-12-24 and is held by no test, since the crash of a process named xctest fails whatever UI test runs on the Mac at
/// that time. `say` is told where the reports may not be whole. It throws where there are reports and it is not known
/// whose they are, and where macOS had a crash of a process of the tests' name and may have written no report of it. A
/// folder that is full is said and no more, as that alone tells of no crash: refused for it, every commit would fail on
/// that Mac until somebody emptied the folder.
func reportsOfCrashes(
  inTestsBuiltIn derivedData: String, since before: Result<CrashReportsHeld, any Error>,
  asking questions: QuestionsAfterXcodesTests,
  say: (String) -> Void
) throws -> [String] {
  if let notWhole = try whatKeepsTheReportsFromBeingWhole(questions) {
    say(
      "\(notWhole): whether a process of these tests crashed as it exited after the last report is not known, and the "
        + "reports that are there are read")
  }
  let folder = questions.reports
  let processes = processes(ofTheTestsBuiltIn: derivedData)
  let now: CrashReportsHeld
  let written: [String]
  let allRenewed: [String]
  do {
    let before = try before.get()
    now = try CrashReportsHeld(in: folder)
    written = now.written(since: before)
    allRenewed = now.renewed(since: before)
  } catch {
    throw Refused(
      "whether a process that held them crashed as it exited is not known, as macOS's reports of crashes in "
        + "\(folder) cannot be read: \(error)")
  }
  do {
    let own = try reportsOfTheTests(builtIn: derivedData, among: written, asking: questions)
    if !own.isEmpty { return own }
  } catch {
    try refuseIfInterrupted()
    throw Refused(
      "a process that held them may have crashed as it exited: macOS wrote reports of crashes since they began, and "
        + "\(error)\nread whether one of the reports is of these tests, and where none is, run it again: "
        + written.joined(separator: ", "))
  }
  for process in processes {
    let renewed = allRenewed.filter { isReport($0, ofA: process) }
    guard renewed.isEmpty else {
      throw Refused(
        "a process that held them may have crashed as it exited: since they began macOS had a crash of a process named "
          + "\(process), and it \(saidOfRenewed(renewed))\nmake room for its next report, and run it again: "
          + removingReports(ofA: process, in: folder))
    }
  }
  for process in processes where now.count(ofA: process) >= reportsMacOSKeeps {
    say(
      "\(saidOfFull(now, ofA: process, in: folder)): whether a process of these tests crashed as it exited is not known, as its report may not have been "
        + "written")
  }
  return []
}

/// Those of `reports` that name a program of the tests built in `derivedData`, whatever the process was named: it is the
/// app where one holds the tests. It throws why that is not known of each.
func reportsOfTheTests(
  builtIn derivedData: String, among reports: [String], asking questions: QuestionsAfterXcodesTests
) throws -> [String] {
  if reports.isEmpty { return [] }
  let ids = try identifiersOfTheTests(builtIn: derivedData, asking: questions)
  return try reports.filter { report in
    let text: String
    do {
      text = String(decoding: try Data(contentsOf: URL(fileURLWithPath: report)), as: UTF8.self)
        .lowercased()
    } catch {
      // one may be put away meanwhile
      if !FileManager.default.fileExists(atPath: report) { return false }
      throw Refused("\(report) cannot be read: \(error)")
    }
    return ids.contains { text.contains($0) }
  }
}

/// By which a report is told to be of the tests built in `derivedData`. It throws why there are none.
func identifiersOfTheTests(
  builtIn derivedData: String, asking questions: QuestionsAfterXcodesTests
) throws -> [String] {
  let products = "\(derivedData)/Build/Products"
  let bundles = testBundles(in: products)
  if bundles.isEmpty {
    throw Refused(
      "\(products) holds no test bundle with a program, by which a report is told to be of these tests or not"
    )
  }
  let printed: String
  do {
    printed = try answer(
      ["xcrun", "dwarfdump", "--uuid"] + bundles, stoppingAfter: questions.secondsForAnAnswer)
  } catch {
    throw Refused(
      "xcrun dwarfdump --uuid, by which a report is told to be of these tests or not, gave no answer: \(error)"
    )
  }
  let ids = buildIdentifiers(printedByDwarfdump: printed)
  if ids.isEmpty {
    throw Refused(
      "xcrun dwarfdump --uuid, by which a report is told to be of these tests or not, named no UUID of "
        + "\(bundles.joined(separator: " ")): \(printed.isEmpty ? "it printed nothing" : printed)")
  }
  return ids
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
  private var dates: [String: Date] = [:]

  init(in folder: String) throws {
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

  /// Those of `before` that macOS dated anew since, as a crash came for which it had no room (`reportsMacOSKeeps`).
  func renewed(since before: CrashReportsHeld) -> [String] {
    dates.filter { path, date in before.dates[path].map { $0 < date } ?? false }.keys.sorted()
  }

  func count(ofA process: String) -> Int { dates.keys.count { isReport($0, ofA: process) } }
}

/// The end of a sentence that begins with macOS and a crash it had.
func saidOfRenewed(_ reports: [String]) -> String {
  "may have written no report of it, as it dated an old one anew, which it does once it keeps \(reportsMacOSKeeps) of one "
    + "name: \(reports.joined(separator: ", "))"
}

/// Of a folder that holds as many reports of processes of one name as macOS keeps, or more.
func saidOfFull(_ held: CrashReportsHeld, ofA process: String, in folder: String) -> String {
  "\(folder) holds \(held.count(ofA: process)) reports of crashes of \(process), and macOS keeps \(reportsMacOSKeeps) of "
    + "one name (\(removingReports(ofA: process, in: folder)) makes room)"
}

/// Whether macOS named the file for a crash of a process of the name `process`: `xctest-2026-12-24-101500.ips`, a part of
/// the second after that where one of the name was there.
func isReport(_ path: String, ofA process: String) -> Bool {
  let file = (path as NSString).lastPathComponent
  guard file.hasPrefix("\(process)-") else { return false }
  return file.dropFirst(process.count + 1)
    .wholeMatch(of: /\d{4}-\d\d-\d\d-\d{6}(?:\.\d+)?\.ips/) != nil
}

/// The command that removes the reports of a process of the name.
private func removingReports(ofA process: String, in folder: String) -> String {
  "rm \"\(folder)/\(process)-\"[0-9][0-9][0-9][0-9]-*.ips"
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

/// The names of the programs of the apps built in `derivedData`.
func appsBuilt(in derivedData: String) -> [String] {
  let products = "\(derivedData)/Build/Products"
  let paths = FileManager.default.enumerator(atPath: products)?.compactMap { $0 as? String } ?? []
  return paths.filter { $0.hasSuffix(".app") }.compactMap {
    Bundle(path: "\(products)/\($0)")?.executableURL?.lastPathComponent
  }
}

private func bundlesOfTests(in folder: String) -> [String] {
  let paths = FileManager.default.enumerator(atPath: folder)?.compactMap { $0 as? String } ?? []
  return paths.filter { $0.hasSuffix(".xctest") }
}

/// The program of each test bundle in `folder`, the one of an app that hosts its tests inside that app: of all a test
/// process loads, this alone is no other project's too, as each loads Xcode's own libraries.
private func testBundles(in folder: String) -> [String] {
  bundlesOfTests(in: folder).compactMap {
    Bundle(path: "\(folder)/\($0)")?.executablePath
  }.sorted()
}

/// By which a report names a program it was built as, for each processor it was built for: the path beside it is cut
/// short, as `/Users/USER/*/ProbeTests`.
func buildIdentifiers(printedByDwarfdump text: String) -> [String] {
  text.split(separator: "\n").compactMap { line in
    line.firstMatch(of: /^UUID: ([0-9A-F-]{36})\s/).map { $0.output.1.lowercased() }
  }
}
