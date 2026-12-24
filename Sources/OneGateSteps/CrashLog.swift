package import Foundation

/// The bytes of one line that are read of what a program prints of crashes: some 40 times the longest that `log show`
/// printed of 32 crashes on macOS 27.3.1. A longer one refuses the whole answer.
private let bytesOfALineRead = 1 << 16
/// The crashes that are kept of one answer of the log, and the processes of one run's tests. More refuse the whole answer.
private let crashesRead = 1000

/// A crash whose report macOS was done with, as its log tells it.
package struct CrashInTheLog: Equatable, Sendable {
  /// The number of the process that crashed.
  package let number: Int32
  package let process: String
  /// When macOS began its report, which was within 0.3 s of the end of the process on a Mac at rest.
  package let began: Date
  /// macOS's words on what came of the report, nil where it said none.
  package let result: String?

  /// The file macOS says it saved the report as.
  package var savedAs: String? {
    result?.wholeMatch(of: /client log create type 309 result success: (.+)/)
      .map { String($0.output.1) }
  }
}

/// What macOS's log tells of the crashes of one user's processes.
package struct CrashesInTheLog: Equatable, Sendable {
  package fileprivate(set) var ended: [CrashInTheLog] = []
  /// The numbers of the processes whose report macOS still wrote.
  package internal(set) var underWay: [Int32] = []
  /// How many it tells of whose lines are left out, as another user's ReportCrashService wrote them.
  fileprivate(set) var ofOtherUsers = 0

  /// Those since `start` of processes named `processes` of which `held` has no report: macOS saved none, or it is gone.
  func withNoReport(
    of processes: [String], since start: Date, in held: CrashReportsHeld
  ) -> [CrashInTheLog] {
    ended.filter { crash in
      processes.contains(crash.process) && crash.began >= start
        && !(crash.savedAs.map(held.holds) ?? false)
    }
  }

  func tells(ofA process: String) -> Bool { ended.contains { $0.process == process } }
}

/// Whether a ReportCrashService of a user's runs.
enum ReporterOfCrashes: Equatable {
  case none
  case runs
  /// With what is said of the question.
  case notKnown(String)

  init(asking questions: QuestionsAfterXcodesTests) throws {
    // not ps, which on macOS no program in a sandbox may start, as it is setuid root, and which reads more than names
    let words = ["pgrep", "-U", "\(questions.user)", "-x", reportWriter]
    func noAnswer(as why: String) throws -> ReporterOfCrashes {
      try refuseIfInterrupted()
      return .notKnown(
        "\(words.joined(separator: " ")), asked whether macOS was still writing the report of a crash, gave no answer "
          + "(\(onOneLineWithoutKeys(why)))")
    }
    let ended: End
    let text: OutputAndErrors
    do { (ended, text) = try attempt(words, stoppingAfter: questions.secondsForAnAnswer) } catch {
      self = try noAnswer(as: "\(error)")
      return
    }
    switch ended {
    case .exited(0): self = .runs
    // what pgrep ends with where it finds none
    case .exited(1): self = .none
    default:
      let text = text.asOneLog
      self = try noAnswer(as: "it ended with \(ended)\(text.isEmpty ? "" : ": \(text)")")
    }
  }
}

/// macOS's log as it was asked for crashes, and why a crash may be missing from it, or a report from their folder, all the
/// same: macOS was still writing one, or whether it was is not known, as on a busy Mac. That says nothing of the tests.
struct CrashesAsked {
  let log: Result<CrashesInTheLog, any Error>
  let notWhole: String?

  /// Asked no sooner than `questions.secondsUntilTheLog` after the tests' `end`; then once no reporter runs, so that all that
  /// one wrote is in the log; and again while the log tells of a report that is not done. All that waits for
  /// `questions.secondsForAReport` at the most, by `clock`, and `sleep` lets it go on. A log that cannot be read is asked
  /// once, and its reports are whole then as no reporter runs.
  init(
    after end: ContinuousClock.Instant, within questions: QuestionsAfterXcodesTests,
    clock: () -> ContinuousClock.Instant, sleep: (Duration) -> Void,
    reporter: () throws -> ReporterOfCrashes, log ask: () throws -> CrashesInTheLog
  ) throws {
    let early = clock().duration(to: end + .seconds(questions.secondsUntilTheLog))
    if early > .zero { sleep(early) }
    let limit = clock() + .seconds(questions.secondsForAReport)
    let stillWriting =
      "macOS was still writing the report of a crash after \(questions.secondsForAReport) s"
    while true {
      try refuseIfInterrupted()
      let reporter = try reporter()
      if reporter == .runs, clock() < limit {
        sleep(.milliseconds(100))
        continue
      }
      let log = Result { try ask() }
      try refuseIfInterrupted()
      var notWhole: String? =
        switch reporter {
        case .none: nil
        case .runs: stillWriting
        case .notKnown(let why): why
        }
      if case .success(let told) = log, !told.underWay.isEmpty {
        if clock() < limit {
          sleep(.milliseconds(200))
          continue
        }
        notWhole =
          "\(stillWriting), by its log of process "
          + told.underWay.map(String.init).joined(separator: ", ")
      }
      (self.log, self.notWhole) = (log, notWhole)
      return
    }
  }

  /// Of this machine, for the crashes since `start`.
  init(
    since start: Date, tests end: ContinuousClock.Instant,
    asking questions: QuestionsAfterXcodesTests
  ) throws {
    try self.init(
      after: end, within: questions, clock: { .now },
      sleep: { Thread.sleep(forTimeInterval: $0 / .seconds(1)) },
      reporter: { try ReporterOfCrashes(asking: questions) },
      log: { try CrashesInTheLog(since: start, asking: questions) })
  }
}

/// What `CrashesAsked` has of the log, for a program that asks for it alone.
package func crashesInTheLog(
  since start: Date, tests end: ContinuousClock.Instant, asking questions: QuestionsAfterXcodesTests
) throws -> CrashesInTheLog {
  try CrashesAsked(since: start, tests: end, asking: questions).log.get()
}

extension CrashesInTheLog {
  /// The crashes of processes of `questions.user` that macOS's log tells of since `start`. It throws where the log cannot be
  /// read, or not to its end.
  ///
  /// The log is what tells of a crash that macOS saved no report of (`reportsMacOSKeeps`). As recorded on macOS 27.3.1 on
  /// 2026-12-25, of 32 crashes:
  /// - macOS starts one ReportCrashService for each, so that two at one time are told apart by the number of that process,
  ///   which stands in each of its lines beside the number of the one that crashed, its name and what came of the report.
  /// - The first line of a crash came within 0.3 s of the end of its process, and the last within 0.5 s, and an answer held
  ///   lines written after it was asked for. That was on a Mac at rest: so a second is waited for, and then the reporter
  ///   that runs. A crash that macOS begins to take up after that second is not seen here.
  /// - Only what is read here is of the level that `log show` prints unasked and macOS keeps on the disk. The line that has
  ///   the number and the name in one ("osa_update: Pid …") is of the level below it, and is not read.
  /// - An exit test that crashes as it is to is there too, by a ReportCrashService of root's, where that of a crash that
  ///   nobody meant is the user's own: the lines of another user are left out, and counted.
  fileprivate init(since start: Date, asking questions: QuestionsAfterXcodesTests) throws {
    // `log show` is said by its manual to need no rights, and its files are for root and the group admin alone: whether it
    // fails for another user or tells of nothing is not known, and nothing may not be taken for no crash
    guard unsafe access(questions.filesOfTheLog, R_OK) == 0 else {
      throw Refused(
        unsafe "this process may not read \(questions.filesOfTheLog), which macOS lets its administrators alone read, and which a sandbox may hide: \(String(cString: strerror(errno)))"
      )
    }
    self = try reading(
      whatIsPrintedBy: [
        "log", "show", "--start", "@\(Int(start.timeIntervalSince1970))", "--style", "ndjson",
        "--predicate", "process == \"\(reportWriter)\"",
      ], in: "/", stoppingAfter: questions.secondsForAnAnswer
    ) { try crashes(toldBy: &$0, of: questions.user) }
  }
}

/// The program that writes the reports, as each of its lines names it: any other may have the same name.
private let pathOfTheReporter =
  "/System/Library/PrivateFrameworks/OSAnalyticsPrivate.framework/XPCServices/ReportCrashService.xpc/Contents/MacOS/"
  + reportWriter

/// The crashes that `lines`, which `log show --style ndjson` printed, tell of processes of `user`.
func crashes(toldBy lines: inout BytesRead, of user: UInt32) throws -> CrashesInTheLog {
  struct Line: Decodable {
    let eventMessage: String?
    let processID: Int32?
    let userID: UInt32?
    let processImagePath: String?
    let timestamp: String?
    /// 1 in the last line alone, which says how many there were.
    let finished: Int?
  }
  struct Begun {
    let number: Int32
    let at: Date
    var result: String?
  }
  var told = CrashesInTheLog()
  /// By the number of the process that writes the report.
  var begun: [Int32: Begun] = [:]
  var isWhole = false
  let decoder = JSONDecoder()
  while let text = try lines.part(endedBy: UInt8(ascii: "\n"), atMost: bytesOfALineRead) {
    let line: Line
    do { line = try decoder.decode(Line.self, from: Data(text)) } catch {
      throw Refused(
        "a line of it is no JSON of a line of the log: \(cutWithoutKeys(String(decoding: text, as: UTF8.self), to: .firstCharacters(200)).text)"
      )
    }
    if line.finished == 1 { isWhole = true }
    guard let said = line.eventMessage, let writer = line.processID,
      line.processImagePath == pathOfTheReporter
    else { continue }
    let crash = said.wholeMatch(of: /Parsing corpse data for pid (\d+)/)
    guard line.userID == user else {
      if crash != nil { told.ofOtherUsers += 1 }
      continue
    }
    if let crash {
      guard begun[writer] == nil, let number = Int32(crash.output.1),
        let at = line.timestamp.flatMap(date(ofACrash:))
      else {
        throw Refused(
          "\(reportWriter) \(writer) says otherwise than on macOS 27.3.1 which crash it reports: \(said) (at "
            + "\(line.timestamp ?? "no time"))")
      }
      guard told.ended.count + begun.count < crashesRead else {
        throw Refused("it tells of more than \(crashesRead) crashes, and no more are read")
      }
      begun[writer] = Begun(number: number, at: at)
    } else if said.hasPrefix("client log create type 309 result ") {
      begun[writer]?.result = said
    } else if let end = said.wholeMatch(
      of: /logGenerationTiming: RCS elapsedTime=\S+ for (.+)\[(\d+)\]/),
      let crash = begun.removeValue(forKey: writer), end.output.2 == "309"
    {
      // 309 is what macOS numbers a crash, and no other thing it reports
      told.ended.append(
        CrashInTheLog(
          number: crash.number, process: String(end.output.1), began: crash.at, result: crash.result
        ))
    }
  }
  guard isWhole else {
    throw Refused("it ended before the line by which log show says that it is whole")
  }
  told.underWay = begun.values.map(\.number).sorted()
  return told
}

/// The numbers of the processes that ran the tests of a run, by what `xcresulttool export diagnostics` wrote of its result
/// bundle into `folder`: a file scheduling.log for each run of a bundle, with lines as "2026-12-24 21:46:19 +0000: Worker
/// <XCTHTestRunner: 0x7b4fa3c000, PID: 14085, device: My Mac> finished bootstrapping", as was seen with Xcode 27.2 of unit
/// tests on macOS. It throws where none is there, as nothing tells then whose a crash was.
func numbersOfTheTestsProcesses(toldIn folder: String) throws -> Set<Int32> {
  let name = "scheduling.log"
  var numbers: Set<Int32> = []
  let files = FileManager.default.enumerator(atPath: folder)
  while let file = files?.nextObject() as? String {
    guard (file as NSString).lastPathComponent == name else { continue }
    var lines = try BytesRead(
      file: "\(folder)/\(file)", printedBy: ["xcrun", "xcresulttool", "export", "diagnostics"])
    while let line = try lines.part(endedBy: UInt8(ascii: "\n"), atMost: bytesOfALineRead) {
      guard
        let worker = String(decoding: line, as: UTF8.self)
          .firstMatch(of: /: Worker <.*?\bPID: (\d+)/),
        let number = Int32(worker.output.1), number > 0
      else { continue }
      numbers.insert(number)
      guard numbers.count <= crashesRead else {
        throw Refused("\(name) names more than \(crashesRead) processes, and no more are read")
      }
    }
  }
  guard !numbers.isEmpty else {
    throw Refused(
      "what xcrun xcresulttool export diagnostics wrote of the run names no process of its tests in a \(name)"
    )
  }
  return numbers
}

/// Whose a crash was that macOS saved no report of.
enum WhoseCrash: Equatable {
  /// Of a process that ran this run's tests, by its number.
  case theTests
  case anothers
  /// With why.
  case notKnown(String)
}

/// The processes that ran the tests of a run, as asked once of its record, and how long that took.
struct NumbersOfTheTests {
  let numbers: Result<Set<Int32>, any Error>
  let seconds: Int64

  init(asking ask: () throws -> Set<Int32>) throws {
    let began = ContinuousClock.now
    numbers = Result { try ask() }
    try refuseIfInterrupted()
    seconds = OneGateSteps.seconds(since: began)
  }

  /// `programs` are the names of what the run built and of the apps that hold its tests: one of them may have run beside
  /// the tests, so that a number which is none of theirs tells of no other's crash. Xcode's xctest, which runs each
  /// repository's, is none.
  func whose(_ crash: CrashInTheLog, beside programs: Set<String>) -> WhoseCrash {
    switch numbers {
    case .failure(let error):
      return .notKnown(
        "the numbers of the processes that ran these tests are not known: \(onOneLineWithoutKeys("\(error)"))"
      )
    case .success(let numbers) where numbers.contains(crash.number): return .theTests
    case .success where programs.contains(crash.process):
      return .notKnown(
        "these tests ran in \(said), and this run built a program named \(crash.process) too")
    case .success: return .anothers
    }
  }

  var said: String {
    let all = ((try? numbers.get()) ?? []).sorted().map(String.init)
    return (all.count == 1 ? "process " : "the processes ") + all.joined(separator: ", ")
  }

  var saidOfTheTime: String {
    "the run's record was asked for the numbers of its tests' processes in \(seconds)s"
  }
}

extension CrashInTheLog {
  /// What the log tells of it: a noun, for the middle of a sentence.
  var said: String {
    "a crash of \(process), process \(number), at \(began.formatted(.iso8601)), and "
      + (savedAs == nil
        ? "macOS saved no report of it" : "the report that macOS saved of it is gone")
      + " (\(result ?? "with no word on why"))"
  }
}
