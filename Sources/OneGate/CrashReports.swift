import Foundation

/// The program macOS starts to write the report of a crash, and only for as long as it writes it.
private let reportWriter = "ReportCrashService"

/// The reports of one name past which macOS saves no more in a user's folder.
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

/// The newest reports of macOS, of a crash since `start` of a process that held one of the test bundles built in
/// `derivedData`, by the file of each. A process that crashes as it exits, after its last test, is told by its report
/// alone: xcodebuild ends with 0, and neither its lines nor its result bundle name the crash, as was seen with Xcode 27.2
/// on macOS 27.3.1 on 2026-12-24 and is held by no test, since the crash of a process named xctest fails whatever UI test
/// runs on the Mac at that time. `say` is told where the reports may not be whole yet. It throws where there are reports
/// and it is not known whose they are.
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
  let reports: [String]
  do { reports = try crashReports(in: questions.reports, since: start) } catch {
    throw Refused(
      "whether a process that held them crashed as it exited is not known, as macOS's reports of crashes in "
        + "\(questions.reports) cannot be read: \(error)")
  }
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

/// The files of `folder` that hold a crash and were written since `start`. A Mac that never wrote one has no such folder.
func crashReports(in folder: String, since start: Date) throws -> [String] {
  let files = FileManager.default
  guard files.fileExists(atPath: folder) else { return [] }
  return try files.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".ips") }.map {
    "\(folder)/\($0)"
  }.filter { path in
    // one may be put away meanwhile
    guard let written = try? files.attributesOfItem(atPath: path)[.modificationDate] as? Date
    else { return false }
    return written >= start
  }.sorted()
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
func removingReports(ofA process: String, in folder: String) -> String {
  "rm \"\(folder)/\(process)-\"[0-9]*.ips"
}

/// The program of each test bundle in `folder`, the one of an app that hosts its tests inside that app: of all a test
/// process loads, this alone is no other project's too, as each loads Xcode's own libraries.
private func testBundles(in folder: String) -> [String] {
  let paths = FileManager.default.enumerator(atPath: folder)?.compactMap { $0 as? String } ?? []
  return paths.filter { $0.hasSuffix(".xctest") }.compactMap {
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
