import Foundation

/// The program macOS starts to write the report of a crash, and only for as long as it writes it.
private let reportWriter = "ReportCrashService"

/// The reports of processes of one name that macOS keeps in a folder, whatever their days, as read on macOS 27.3.1 in what
/// writes them and seen by writing some with it to a folder of a test's own. Files in the folder Retired there count for
/// nothing, and removing one makes room at once. Of a crash past them:
/// - where the same crash is among those kept, it writes nothing, and dates one of these anew;
/// - where another crash is there more than once, it deletes the oldest report of that one, dates another of it anew, and
///   writes the new report;
/// - where all those kept are of different crashes, it writes nothing and dates nothing anew.
let reportsMacOSKeeps = 25

/// What a run of `xcodebuild-test` asks the machine once its tests have ended, and for how long: this machine's, or a
/// test's own.
struct QuestionsAfterXcodesTests: Sendable {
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

/// The reports of macOS of a crash since `start` of a process that held one of the test bundles built in `derivedData`, by
/// the file of each. A process that crashes as it exits, after its last test, is told by its report alone: xcodebuild ends
/// with 0, and neither its lines nor its result bundle name the crash, as was seen with Xcode 27.2 on macOS 27.3.1 on
/// 2026-12-24 and is held by no test, since the crash of a process named xctest fails whatever UI test runs on the Mac at
/// that time. `say` is told where the reports may not be whole. It throws where there are reports and it is not known
/// whose they are, and where macOS had a crash of a process of the tests' name and may have written no report of it. A
/// folder that is full is said and no more, as that alone tells of no crash: refused for it, every commit would fail on
/// that Mac until somebody emptied the folder.
func reportsOfCrashes(
  inTestsBuiltIn derivedData: String, since start: Date,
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
  let found: CrashReportsSince
  let full: [FullOfReports]
  do {
    found = try crashReports(in: folder, since: start)
    full = try processes.compactMap {
      try FullOfReports(ofA: $0, in: folder)
    }
  } catch {
    throw Refused(
      "whether a process that held them crashed as it exited is not known, as macOS's reports of crashes in "
        + "\(folder) cannot be read: \(error)")
  }
  let own = try ofTheTests(built: derivedData, among: found.written, asking: questions)
  if !own.isEmpty { return own }
  for process in processes {
    let renewed = found.renewed.filter { isReport($0, ofA: process) }
    guard renewed.isEmpty else {
      throw Refused(
        "a process that held them may have crashed as it exited: since they began macOS had a crash of a process named "
          + "\(process), and it \(saidOfRenewed(renewed))\nmake room for its next report, and run it again: "
          + removingReports(ofA: process, in: folder))
    }
  }
  for one in full {
    say(
      "\(one): whether a process of these tests crashed as it exited is not known, as its report may not have been "
        + "written")
  }
  return []
}

/// Those of `reports` that name a program of the tests built in `derivedData`.
private func ofTheTests(
  built derivedData: String, among reports: [String], asking questions: QuestionsAfterXcodesTests
) throws -> [String] {
  if reports.isEmpty { return [] }
  func whoseTheyAreIsNotKnown(as why: String) -> Refused {
    Refused(
      "a process that held them may have crashed as it exited: macOS wrote reports of crashes since they began, and \(why)\n"
        + "read whether one of the reports is of these tests, and where none is, run it again: "
        + reports.joined(separator: ", "))
  }
  let ids: [String]
  do { ids = try identifiersOfTheTests(builtIn: derivedData, asking: questions) } catch {
    try refuseIfInterrupted()
    throw whoseTheyAreIsNotKnown(as: "\(error)")
  }
  return try reports.filter { report in
    let text: String
    do {
      text = String(decoding: try Data(contentsOf: URL(fileURLWithPath: report)), as: UTF8.self)
        .lowercased()
    } catch {
      // one may be put away meanwhile
      if !FileManager.default.fileExists(atPath: report) { return false }
      throw whoseTheyAreIsNotKnown(as: "\(report) cannot be read: \(error)")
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
    let text: String
    do { (ended, text) = try attempt(words, stoppingAfter: questions.secondsForAnAnswer) } catch {
      return try noAnswer(as: "\(error)")
    }
    // what pgrep ends with where it finds none
    if ended == .exited(1) { return nil }
    guard ended == .exited(0) else {
      return try noAnswer(as: "it ended with \(ended)\(text.isEmpty ? "" : ": \(text)")")
    }
    guard ContinuousClock.now < limit else {
      return "macOS was still writing the report of a crash after \(questions.secondsForAReport) s"
    }
    usleep(100_000)
  }
}

/// The reports of crashes in a folder that bear a date since some time.
struct CrashReportsSince: Equatable {
  /// Of a crash since then, or of one whose time cannot be read.
  var written: [String] = []
  /// Of a crash before it, dated anew by macOS as a later one came for which it had no room (`reportsMacOSKeeps`).
  var renewed: [String] = []
}

/// The files of `folder` that hold a crash and bear a date since `start`. A Mac that never wrote one has no such folder.
func crashReports(in folder: String, since start: Date) throws -> CrashReportsSince {
  let files = FileManager.default
  return try filesOfReports(in: folder).reduce(into: CrashReportsSince()) { found, path in
    // one may be put away meanwhile
    guard let dated = try? files.attributesOfItem(atPath: path)[.modificationDate] as? Date,
      dated >= start
    else { return }
    if let crashed = timeOfTheCrash(in: path), crashed < start {
      found.renewed.append(path)
    } else {
      found.written.append(path)
    }
  }
}

private func filesOfReports(in folder: String) throws -> [String] {
  guard FileManager.default.fileExists(atPath: folder) else { return [] }
  return try FileManager.default.contentsOfDirectory(atPath: folder).filter {
    $0.hasSuffix(".ips")
  }.map { "\(folder)/\($0)" }.sorted()
}

/// When the process of a report crashed, as the report says: `2026-12-24 14:01:01.6116 +0800`.
private func timeOfTheCrash(in path: String) -> Date? {
  struct Body: Decodable { let captureTime: String }
  // the report is a JSON of its own after a line of what it is
  guard let text = FileManager.default.contents(atPath: path),
    let line = text.firstIndex(of: UInt8(ascii: "\n")),
    let body = try? JSONDecoder().decode(Body.self, from: Data(text[line...]))
  else { return nil }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSS Z"
  return format.date(from: body.captureTime)
}

/// The end of a sentence that begins with macOS and a crash it had.
func saidOfRenewed(_ reports: [String]) -> String {
  "may have written no report of it, as it dated an old one anew, which it does once it keeps \(reportsMacOSKeeps) of one "
    + "name: \(reports.joined(separator: ", "))"
}

/// A folder that holds as many reports of processes of one name as macOS keeps.
struct FullOfReports: CustomStringConvertible {
  let description: String

  /// Nil where there is room.
  init?(ofA process: String, in folder: String) throws {
    let kept = try filesOfReports(in: folder).filter { isReport($0, ofA: process) }.count
    if kept < reportsMacOSKeeps { return nil }
    description =
      "\(folder) holds \(kept) reports of crashes of \(process), and macOS keeps \(reportsMacOSKeeps) of one name "
      + "(\(removingReports(ofA: process, in: folder)) makes room)"
  }
}

/// Whether macOS named the file for a crash of a process of the name `process`: `xctest-2026-12-24-101500.ips`, a part of
/// the second after that where one of the name was there.
func isReport(_ path: String, ofA process: String) -> Bool {
  let file = (path as NSString).lastPathComponent
  guard file.hasPrefix("\(process)-") else { return false }
  return file.dropFirst(process.count + 1)
    .wholeMatch(of: /\d{4}-\d\d-\d\d-\d{6}(?:\.\d+)?\.ips/) != nil
}

/// The command that removes the reports `isReport` takes for a process of the name.
private func removingReports(ofA process: String, in folder: String) -> String {
  "rm \"\(folder)/\(process)-\"[0-9]*.ips"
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
