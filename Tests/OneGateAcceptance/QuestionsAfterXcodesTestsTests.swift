import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What is asked of the machine once xcodebuild has ended, by stand-ins of xcodebuild, xcrun and pgrep: a machine too busy
/// to answer takes nothing from what the tests came to.

/// Builds a bundle of one test, lists it, and ends its run with 0, a record left and, where the file `crashed` is there,
/// a report of macOS that names the bundle's program.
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

/// Runs one "xcodebuild-test" on the stand-ins, each question after its tests given `seconds`.
private func run(_ planted: [String: String], seconds: Int = 3) throws -> Ran {
  try inRepository([
    "Tests/a.swift": "a", ".gitignore": "dd/\nstate/\n",
    "one-gate.json": """
    {"systems": ["macOS"], "parts": [{"part": "p", "steps": [{"step": "tests", "reads": ["Tests"], "xcodebuild-test": {
      "project": "Kite.xcodeproj", "scheme": "Kite", "destination": "platform=macOS", "derived-data": "dd"}}]}]}
    """,
  ]) { folder in
    let state = "\(folder)/state"
    try write(
      [
        "xcodebuild": xcodebuild, "xcrun": xcrun, "pgrep": pgrep, "Info.plist": bundlesInfo,
        "asked": "", "reports/.keep": "",
      ].merging(planted) { $1 }, in: state)
    for program in ["xcodebuild", "xcrun", "pgrep"] { try makeExecutable("\(state)/\(program)") }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let (end, text) = try attempt(
      [
        try besideTheTests("interrupted-gate"), "steps-of-xcodebuild", "\(state)/reports",
        "\(seconds)",
      ], in: folder,
      environment: .ofThisProcess(adding: [
        // by which Foundation finds the home on macOS, and by no HOME
        "PATH": "\(state):\(path)", "HOME": "\(state)/home", "CFFIXED_USER_HOME": "\(state)/home",
      ]), stoppingAfter: 50)
    let record = text.firstMatch(of: /\(the run's whole record: ([^)]+)\)/)?.output.1
    return Ran(
      end: end, text: text, reports: "\(state)/reports",
      asked: try String(contentsOfFile: "\(state)/asked", encoding: .utf8),
      record: record.flatMap { try? String(contentsOfFile: "\($0)/record", encoding: .utf8) })
  }
}

/// Whether a report is being written says when their folder may be read, and nothing of the tests.
@Test(arguments: [
  ("exec sleep 60", "it ended with its stop past its bound of 3 s, "),
  ("echo 'no such\nlist' >&2; exit 3", "it ended with exit status 3: no such list): "),
])
func aQuestionForTheReportBeingWrittenThatHasNoAnswerFailsNoStep(does: String, why: String) throws {
  let ran = try run(["pgrep-does": does])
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
  let ran = try run(["pgrep-does": "exit 0"], seconds: 1)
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
@Test(arguments: ["exec sleep 60", "echo 'no such file' >&2; exit 1"])
func aReportThatNothingTellsWhoseItIsFailsTheStepByThoseWords(does: String) throws {
  let ran = try run(["dwarfdump-does": does, "crashed": ""])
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
@Test(arguments: ["exec sleep 60", "echo 'it is locked' >&2; exit 64", "echo '{'; exit 0"])
func aRecordThatCannotBeReadFailsTheStepAndIsKept(does: String) throws {
  let ran = try run(["xcresulttool-does": does])
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains(
      "xcodebuild ended with exit status 0, and its record, which alone says what each test came to, could not be read by "
        + "xcrun xcresulttool: "), "\(ran.text)")
  #expect(!ran.text.contains(testsRan), "\(ran.text)")
  #expect(ran.record == "what each test came to\n", "\(ran.text)")
}
