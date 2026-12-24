import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What is asked of the machine once xcodebuild has ended, by stand-ins of xcodebuild, xcrun and pgrep: a machine too busy
/// to answer takes nothing from what the tests came to. One test asks the system itself of a real crash.

/// Builds a bundle of one test, lists it, and ends its run with 0, a record left and, where the file `crashed` is there,
/// a report of macOS that names the bundle's program. The build runs the file `build-does` as well, and the run
/// the file `run-does`, where one is there.
private let xcodebuild = """
  #!/bin/sh
  state=${0%/*}
  for word; do
    case $word in
      build-for-testing)
        mkdir -p dd/Build/Products/KiteTests.xctest
        cp "$state/Info.plist" dd/Build/Products/KiteTests.xctest
        cp "$0" dd/Build/Products/KiteTests.xctest/KiteTests
        [ ! -e "$state/builds-no-program" ] || rm dd/Build/Products/KiteTests.xctest/KiteTests
        [ ! -e "$state/build-does" ] || . "$state/build-does"
        exit ;;
      *.json)
        echo '{"errors": [], "values": [{"enabledTests": [{"identifier": "KiteTests/flies()"}], "disabledTests": []}]}' >"$word"
        exit ;;
      *.xcresult)
        mkdir "$word"
        echo "what each test came to" >"$word/record"
        # a file's time is that of the clock's last tick, some milliseconds back: past the one the run began at
        sleep 0.1
        [ ! -e "$state/crashed" ] || echo "44bc71dd-0c9e-353e-a260-403979b6ccd2" >"$state/reports/KiteTests.ips"
        [ ! -e "$state/crashed-unreadably" ] || mkdir "$state/reports/KiteTests.ips"
        [ ! -e "$state/run-does" ] || . "$state/run-does"
        echo "** TEST EXECUTE SUCCEEDED **"
        exit ;;
    esac
  done
  exit 9
  """

/// Each question of `xcrun` and `pgrep` runs the file `<program>-does` first, where one is there.
private let xcrun = """
  #!/bin/sh
  state=${0%/*}
  [ ! -e "$state/$1-does" ] || . "$state/$1-does"
  case $1 in
    xcresulttool)
      echo '{"testNodes": [{"name": "KiteTests", "nodeType": "Unit test bundle", "children": [
        {"name": "flies()", "nodeType": "Test Case", "nodeIdentifier": "flies()", "result": "Passed"}]}]}' ;;
    dwarfdump) echo "UUID: 44BC71DD-0C9E-353E-A260-403979B6CCD2 (arm64) $3" ;;
  esac
  """

private let pgrep = """
  #!/bin/sh
  state=${0%/*}
  echo "$*" >>"$state/asked"
  [ ! -e "$state/pgrep-does" ] || . "$state/pgrep-does"
  exit 1
  """

private let bundlesInfo = """
  <?xml version="1.0" encoding="UTF-8"?>
  <plist version="1.0"><dict><key>CFBundleExecutable</key><string>KiteTests</string>
  <key>CFBundleIdentifier</key><string>kite.tests</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
  """

private let testsRan = "tests: 1 tests ran, as xcodebuild lists them"

private struct Ran {
  let end: End
  let text: String
  /// The folder of macOS's reports.
  let reports: String
  /// What pgrep was asked.
  let asked: String
  /// What the run's record holds, where a refusal names it.
  let record: String?

  /// Whether `words` stand after the line that says how many tests ran.
  func says(_ words: String) -> Bool {
    guard let line = text.range(of: testsRan) else { return false }
    return text[line.upperBound...].contains(words)
  }
}

/// A repository of one "xcodebuild-test", and in it the folder `state` of the stand-ins, `programs` by their names, and of
/// the files `planted` for them.
private func inTheKitesRepository<Result>(
  programs: [String: String], planted: [String: String],
  _ work: (_ folder: String, _ state: String) throws -> Result
) throws -> Result {
  try inRepository([
    "Tests/a.swift": "a", ".gitignore": "dd/\nstate/\n",
    "one-gate.json": """
    {"systems": ["macOS"], "parts": [{"part": "p", "steps": [{"step": "tests", "reads": ["Tests"], "xcodebuild-test": {
      "project": "Kite.xcodeproj", "scheme": "Kite", "destination": "platform=macOS", "derived-data": "dd"}}]}]}
    """,
  ]) { folder in
    let state = "\(folder)/state"
    try write(programs, in: state)
    for program in programs.keys { try makeExecutable("\(state)/\(program)") }
    try write(["Info.plist": bundlesInfo].merging(planted) { $1 }, in: state)
    return try work(folder, state)
  }
}

/// The seconds each question after the tests is given: few for the one whose stand-in never answers, and as many as no
/// machine needs for each that does.
private struct Seconds {
  var forTheRecord = secondsUntilATestGivesUp
  var forAnAnswer = secondsUntilATestGivesUp
  var forAReport = secondsUntilATestGivesUp
}

/// Runs the "xcodebuild-test" on the stand-ins.
private func run(_ planted: [String: String], seconds: Seconds = Seconds()) throws -> Ran {
  try inTheKitesRepository(
    programs: ["xcodebuild": xcodebuild, "xcrun": xcrun, "pgrep": pgrep],
    planted: ["asked": "", "reports/.keep": ""].merging(planted) { $1 }
  ) { folder, state in
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let (end, text) = try attempt(
      [
        try besideTheTests("interrupted-gate"), "steps-of-xcodebuild", "\(state)/reports",
        "\(seconds.forTheRecord)", "\(seconds.forAnAnswer)", "\(seconds.forAReport)",
      ], in: folder,
      environment: .ofThisProcess(adding: [
        // by which Foundation finds the home on macOS, and by no HOME
        "PATH": "\(state):\(path)", "HOME": "\(state)/home", "CFFIXED_USER_HOME": "\(state)/home",
      ]), stoppingAfter: secondsUntilATestGivesUp)
    let record = text.asOneLog.firstMatch(of: /\(the run's whole record: ([^)]+)\)/)?.output.1
    return Ran(
      end: end, text: text.asOneLog, reports: "\(state)/reports",
      asked: try String(contentsOfFile: "\(state)/asked", encoding: .utf8),
      record: record.flatMap { try? String(contentsOfFile: "\($0)/record", encoding: .utf8) })
  }
}

/// The build and the tests each make the clock of their part go on by a second or more, where a list takes what it takes.
@Test func aStepOfXcodesTestsSaysHowLongItsBuildItsListAndItsTestsTook() throws {
  let ran = try run(["build-does": "sleep 2.1", "run-does": "sleep 1.1"])
  #expect(ran.end == .exited(0), "\(ran.text)")
  let line = try #require(
    ran.text.firstMatch(
      of:
        /p: tests: built in ([0-9]+)s, its tests listed in [0-9]+s and run in ([0-9]+)s, with no wait for a turn/
    ), "\(ran.text)")
  #expect(try #require(Int(line.1)) >= 2)
  #expect(try #require(Int(line.2)) >= 1)
}

/// Whether a report is being written says when their folder may be read, and nothing of the tests.
@Test(arguments: [
  ("exec sleep 900", 3, "it ended with its stop past its bound of 3 s, "),
  (
    "echo 'no such\nlist' >&2; exit 3", secondsUntilATestGivesUp,
    "it ended with exit status 3: no such list): "
  ),
])
func aQuestionForTheReportBeingWrittenThatHasNoAnswerFailsNoStep(
  does: String, seconds: Int, why: String
) throws {
  let ran = try run(["pgrep-does": does], seconds: Seconds(forAnAnswer: seconds))
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.asked == "-x ReportCrashService\n")
  #expect(
    ran.says(
      "tests: pgrep -x ReportCrashService, asked whether macOS was still writing the report of a crash, gave no answer ("
        + why), "\(ran.text)")
  #expect(
    ran.says(
      "): whether a process of these tests crashed as it exited after the last report is not known, and the reports "
        + "that are there are read\n"), "\(ran.text)")
}

@Test func aReportStillBeingWrittenIsToldAndFailsNoStep() throws {
  let ran = try run(["pgrep-does": "exit 0"], seconds: Seconds(forAReport: 1))
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.says("tests: macOS was still writing the report of a crash after 1 s: "), "\(ran.text)")
}

/// The reports that are there are read all the same, and one of these tests fails the step.
@Test func aCrashIsToldThoughWhetherAReportIsBeingWrittenIsNotKnown() throws {
  let ran = try run(["pgrep-does": "exit 3", "crashed": ""])
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says("every test passed, but a process that held them crashed as it exited: "),
    "\(ran.text)")
  #expect(ran.says("\(ran.reports)/KiteTests.ips"), "\(ran.text)")
}

/// A report is there, and nothing says whether it is of these tests: it may be.
@Test(arguments: [
  ("exec sleep 900", 3), ("echo 'no such file' >&2; exit 1", secondsUntilATestGivesUp),
])
func aReportThatNothingTellsWhoseItIsFailsTheStepByThoseWords(does: String, seconds: Int) throws {
  let ran = try run(
    ["dwarfdump-does": does, "crashed": ""], seconds: Seconds(forAnAnswer: seconds))
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says(
      "every test passed, but a process that held them may have crashed as it exited: macOS wrote reports of crashes since "
        + "they began, and xcrun dwarfdump --uuid, by which a report is told to be of these tests or not, gave no answer: "
    ), "\(ran.text)")
  #expect(ran.says("\(ran.reports)/KiteTests.ips"), "\(ran.text)")
  #expect(ran.record == "what each test came to\n", "\(ran.text)")
}

/// What tells a report to be of these tests or not is missing, in the tests' build, in what dwarfdump prints or in the
/// report itself, here a folder of its name: it may be of them, and the step says so.
@Test(arguments: [
  (
    ["crashed": "", "builds-no-program": ""],
    "dd/Build/Products holds no test bundle with a program, by which a report is told to be of these tests or not\n"
  ),
  (
    ["crashed": "", "dwarfdump-does": "exit 0"],
    "named no UUID of "
  ),
  (
    ["crashed": "", "dwarfdump-does": "echo 'warning: no symbols'; exit 0"],
    ": warning: no symbols\n"
  ),
  (["crashed-unreadably": ""], "/reports/KiteTests.ips cannot be read: "),
])
func aReportThatMayBeOfTheseTestsFailsTheStep(planted: [String: String], why: String) throws {
  let ran = try run(planted)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says(
      "every test passed, but a process that held them may have crashed as it exited: macOS wrote reports of crashes since "
        + "they began, and "), "\(ran.text)")
  #expect(ran.says(why), "\(ran.text)")
  #expect(
    ran.says("and where none is, run it again: \(ran.reports)/KiteTests.ips"), "\(ran.text)")
  #expect(ran.record == "what each test came to\n", "\(ran.text)")
}

/// Nothing else says what each test came to, so the step fails, and its record is there for who reads it later.
@Test(arguments: [
  ("exec sleep 900", 3), ("echo 'it is locked' >&2; exit 64", secondsUntilATestGivesUp),
  ("echo '{'; exit 0", secondsUntilATestGivesUp),
])
func aRecordThatCannotBeReadFailsTheStepAndIsKept(does: String, seconds: Int) throws {
  let ran = try run(["xcresulttool-does": does], seconds: Seconds(forTheRecord: seconds))
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains(
      "xcodebuild ended with exit status 0, and its record, which alone says what each test came to, could not be read by "
        + "xcrun xcresulttool: "), "\(ran.text)")
  #expect(!ran.text.contains(testsRan), "\(ran.text)")
  #expect(ran.record == "what each test came to\n", "\(ran.text)")
}

#if os(macOS)
  /// The program that crashes, whose name no other project's program has: a crash of a process named xctest fails whatever
  /// UI test runs on the Mac at that time.
  private let crasher = "interrupted-gate"

  /// The folder macOS writes the reports of the user's crashes in, in the home the system holds of the user, whatever HOME
  /// and CFFIXED_USER_HOME say.
  private func folderOfReports() throws -> String {
    guard let user = unsafe getpwuid(getuid()) else {
      throw Refused(
        "the system holds no user of the number \(getuid()), whose home has the reports")
    }
    return unsafe "\(String(cString: user.pointee.pw_dir))/Library/Logs/DiagnosticReports"
  }

  /// Whether the system answers that this process may not read `folder`, as in a sandbox that hides it: false for one that
  /// is not there and for every other fault, which the test is to fail by.
  private func mayNotRead(_ folder: String) -> Bool {
    do {
      _ = try FileManager.default.contentsOfDirectory(atPath: folder)
      return false
    } catch {
      return (error as? CocoaError)?.code == .fileReadNoPermission
    }
  }

  /// The reports in `folder` of crashes of `crasher`.
  private func reportsOfTheCrasher(in folder: String) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder)
      .filter { $0.hasPrefix("\(crasher)-") && $0.hasSuffix(".ips") }.map { "\(folder)/\($0)" }
  }

  /// The crash, its report and dwarfdump are the system's, and the program is one-gate itself, which looks in the user's
  /// own folder of reports where no CFFIXED_USER_HOME names another home. The stand-in of xcodebuild ends once the report
  /// is there, so what one-gate does while macOS still writes one is not held here. Where the report could not be seen
  /// nothing is crashed, as nobody would remove it.
  @Test(
    .disabled(
      if: try mayNotRead(folderOfReports()),
      """
      this process may not read ~\(NSUserName())/Library/Logs/DiagnosticReports, where macOS writes the reports of \
      crashes, as in a sandbox that hides it: a run outside a sandbox runs this test
      """))
  func aRunWhoseProcessCrashesAsItExitsIsRefusedByMacOSsReportOfIt() throws {
    let xcrunOfTheSystem = try programOnPath("xcrun")
    let contents = "dd/Build/Products/Debug/KiteTests.xctest/Contents"
    let bundle = "\(contents)/MacOS/KiteTests"
    let folderOfReports = try folderOfReports()
    try inTheKitesRepository(
      programs: ["xcodebuild": xcodebuild, "xcrun": xcrun],
      planted: [
        // of bytes no other run's has, and so of a UUID of its own
        "kite.c": "const char kite[] = \"\(UUID().uuidString)\";\n",
        // laid out as Xcode builds one for macOS, in place of the flat one, as one for iOS is
        "build-does": """
        rm -r dd/Build/Products/KiteTests.xctest
        mkdir -p \(contents)/MacOS
        cp "$state/Info.plist" \(contents)
        "\(xcrunOfTheSystem)" clang -bundle -o \(bundle) "$state/kite.c" || exit 9
        "\(xcrunOfTheSystem)" dwarfdump --uuid \(bundle) | cut -d ' ' -f 2 | tr A-F a-f >"$state/uuid"
        """,
        "dwarfdump-does": #"exec "\#(xcrunOfTheSystem)" "$@""#,
        // macOS begins the report some 0.1 s after the process has ended, by when a real xcodebuild still writes its
        // record: this one waits for the report, for some 30 s where none comes
        "run-does": """
        "\(try besideTheTests(crasher))" crashes-as-it-exits "$PWD/\(bundle)"
        ended=$?
        [ $ended = \(128 + SIGABRT) ] || { echo "\(crasher) ended with $ended, and not by SIGABRT"; exit 9; }
        reports="\(folderOfReports)"
        looks=0
        until grep -qsF -f "$state/uuid" "$reports/\(crasher)-"*.ips || [ $looks -ge 600 ]; do
          looks=$((looks + 1))
          sleep 0.05
        done
        """,
      ]
    ) { folder, state in
      let path = try #require(ProcessInfo.processInfo.environment["PATH"])
      let crashed = try attempt(
        [try besideTheTests("one-gate"), "test", "p"], in: folder,
        environment: .ofThisProcess(
          adding: ["PATH": "\(state):\(path)"], leavingOut: ["CFFIXED_USER_HOME"]))
      #expect(crashed.end == .exited(1), "\(crashed.text.asOneLog)")
      #expect(
        crashed.text.asOneLog.contains(
          "every test passed, but a process that held them crashed as it exited: "),
        "\(crashed.text.asOneLog)")
      let printed = try String(contentsOfFile: "\(state)/uuid", encoding: .utf8)
      let uuid = try #require(printed.wholeMatch(of: /([0-9a-f-]{36})\n/), "\(printed)")
      let all = try reportsOfTheCrasher(in: folderOfReports)
      let reports = all.filter {
        // one of another run of this test may be removed meanwhile
        guard let text = FileManager.default.contents(atPath: $0) else { return false }
        return String(decoding: text, as: UTF8.self).lowercased().contains(uuid.output.1)
      }
      for report in reports { try FileManager.default.removeItem(atPath: report) }
      #expect(
        reports.count == 1,
        """
        one report in \(folderOfReports) was to name \(uuid.output.1), the UUID of the bundle, and these do: \(reports). \
        Reports of \(crasher) there: \(all.count). macOS saves no more of one name once some 25 are there: where that is \
        why none came, delete them (rm "\(folderOfReports)/\(crasher)-"*.ips) and run this again
        """)
      #expect(
        crashed.text.asOneLog.contains("names: \(reports.joined(separator: ", "))"),
        "\(crashed.text.asOneLog)")
    }
  }
#endif
