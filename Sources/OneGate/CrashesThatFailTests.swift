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
    ends.filter { !["Passed", "Skipped", "Expected Failure"].contains($0.value) }.keys.sorted()
  }

  /// Each crash that failed a test, by the test.
  private var crashes: [(test: String, crash: CrashNamedByXCTest)] {
    failed.flatMap { test in
      (failures[test] ?? []).compactMap(CrashNamedByXCTest.init).map { (test, $0) }
    }
  }

  /// Whose crash failed tests of a run of xcodebuild that failed, by the reports macOS wrote since `start`; nil where the
  /// record names no such crash. `hasFailedOtherwise` is whether anything but these tests' failures is wrong with the run.
  func crashThatFailedTests(
    builtIn derivedData: String, since start: Date, hasFailedOtherwise: Bool,
    asking questions: QuestionsAfterXcodesTests
  ) throws -> CrashThatFailedTests? {
    let crashes = crashes
    if crashes.isEmpty { return nil }
    let processes = Set(crashes.map(\.crash.process)).sorted()
    let tests = Set(crashes.map(\.test)).sorted().joined(separator: ", ")
    let whatFailed =
      "\(tests) failed as \(processes.joined(separator: " and ")) crashed while a test ran, which XCTest fails each UI test "
      + "for, whichever repository's tests the process held"
    let reports: [CrashReport]
    do {
      reports = try reportsOfTheCrashes(
        of: processes, since: start, inTestsBuiltIn: derivedData, asking: questions)
    } catch let refused as Refused {
      try refuseIfInterrupted()
      return .besideTheFailure("\(whatFailed): \(refused)")
    }
    let own = reports.filter(\.isOfThisRun)
    if !own.isEmpty {
      return .besideTheFailure(
        "\(whatFailed): it was a crash of these tests' own bundle, to be mended by the stack in macOS's report: "
          + own.map(\.path).joined(separator: ", "))
    }
    var left = reports
    var others: [CrashReport] = []
    for (test, crash) in crashes {
      guard let its = left.firstIndex(where: { $0.tells(of: crash) }) else {
        return .besideTheFailure(
          "\(whatFailed): \(CrashReport.whoseIsNotKnown), as no report of its own tells of the crash of \(crash.process)"
            + "\(crash.symbol.map { " in \($0)" } ?? "") that failed \(test)\(CrashReport.named(reports))"
        )
      }
      others.append(left.remove(at: its))
    }
    let whose = others.map { "\($0.programs.joined(separator: ", ")) (\($0.path))" }
      .joined(separator: " and ")
    let itWasAnothers = "\(whatFailed): it held \(whose), which this run did not build"
    let hasAReasonOfItsOwn = failed.contains { test in
      let texts = failures[test] ?? []
      return texts.isEmpty || !texts.allSatisfy { CrashNamedByXCTest($0) != nil }
    }
    return hasFailedOtherwise || hasAReasonOfItsOwn || !failuresOfNoTest.isEmpty
      ? .besideTheFailure("beside that, \(itWasAnothers)") : .ofAnother(itWasAnothers)
  }
}

/// What macOS wrote of one crash, as the judgement of a test that failed for it reads it.
struct CrashReport {
  /// How what is said of a crash begins where its reports do not tell whose it was.
  static let whoseIsNotKnown = "it is not known whose crash it was"

  let path: String
  let process: String
  /// What the thread that crashed stood in.
  let symbols: Set<String>
  /// What the process had loaded that is neither the system's nor Xcode's: of a process that runs tests, their programs.
  let programs: [String]
  /// Whether it names a program built for the run it is asked of.
  let isOfThisRun: Bool

  /// `text` is a line of what the report is and then the report, each a JSON of its own.
  init(_ text: Data, at path: String, builtForThisRun ids: [String]) throws {
    struct Body: Decodable {
      struct Thread: Decodable {
        struct Frame: Decodable { let symbol: String? }
        let frames: [Frame]?
      }
      struct Image: Decodable {
        let name: String?
        let path: String?
      }
      let procName: String
      let faultingThread: Int?
      let threads: [Thread]?
      let usedImages: [Image]?
    }
    guard let line = text.firstIndex(of: UInt8(ascii: "\n")) else {
      throw Refused("it holds one line, and a report of a crash has its JSON after the first")
    }
    let body = try JSONDecoder().decode(Body.self, from: Data(text[line...]))
    let threads = body.threads ?? []
    let crashed = body.faultingThread.flatMap { threads.indices.contains($0) ? threads[$0] : nil }
    self.path = path
    process = body.procName
    symbols = Set((crashed?.frames ?? []).compactMap(\.symbol))
    programs = (body.usedImages ?? []).filter { image in
      guard let path = image.path, image.name != body.procName else { return false }
      return !["/System/", "/usr/lib/", "/Library/", "/Applications/"].contains(
        where: path.hasPrefix)
    }.compactMap(\.name)
    let lowercased = String(decoding: text, as: UTF8.self).lowercased()
    isOfThisRun = ids.contains { lowercased.contains($0) }
  }

  func tells(of crash: CrashNamedByXCTest) -> Bool {
    guard let symbol = crash.symbol else { return false }
    // one that names no program of tests does not tell that it was another's
    return process == crash.process && symbols.contains(symbol) && !programs.isEmpty
  }

  /// The end of a sentence that names the reports there are.
  static func named(_ reports: [CrashReport]) -> String { named(paths: reports.map(\.path)) }

  fileprivate static func named(paths: [String]) -> String {
    paths.isEmpty
      ? "; macOS wrote none since the run began"
      : "; those written since the run began: \(paths.joined(separator: ", "))"
  }
}

/// The reports of crashes of `processes` that macOS wrote since `start`. It throws a refusal that begins with
/// `CrashReport.whoseIsNotKnown` where they do not tell of each crash, or not whether it was of this run.
private func reportsOfTheCrashes(
  of processes: [String], since start: Date, inTestsBuiltIn derivedData: String,
  asking questions: QuestionsAfterXcodesTests
) throws -> [CrashReport] {
  let notWhole = try whatKeepsTheReportsFromBeingWhole(questions)
  let folder = questions.reports
  var paths: [String] = []
  func notKnown(as why: String) -> Refused {
    Refused("\(CrashReport.whoseIsNotKnown), as \(why)\(CrashReport.named(paths: paths))")
  }
  do {
    let written = try crashReports(in: folder, since: start)
    paths = written.filter { path in processes.contains { isReport(path, ofA: $0) } }
    for process in processes {
      let kept = try crashReports(in: folder, since: .distantPast).filter {
        isReport($0, ofA: process)
      }
      if kept.count >= reportsMacOSKeeps {
        throw notKnown(
          as:
            "\(folder) holds \(kept.count) reports of \(process), and macOS saves no more of one name past "
            + "\(reportsMacOSKeeps): \(removingReports(ofA: process, in: folder)) makes room")
      }
    }
  } catch let refused as Refused {
    throw refused
  } catch {
    throw notKnown(as: "macOS's reports of crashes in \(folder) cannot be read: \(error)")
  }
  if let notWhole { throw notKnown(as: notWhole) }
  if paths.isEmpty { return [] }
  let ids: [String]
  do { ids = try identifiersOfTheTests(builtIn: derivedData, asking: questions) } catch {
    try refuseIfInterrupted()
    throw notKnown(as: "\(error)")
  }
  return try paths.map { path in
    do {
      return try CrashReport(
        try Data(contentsOf: URL(fileURLWithPath: path)), at: path, builtForThisRun: ids)
    } catch {
      throw notKnown(as: "\(path) cannot be read: \(error)")
    }
  }
}
