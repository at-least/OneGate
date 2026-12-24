import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What is asked of the machine once xcodebuild has ended, by stand-ins of xcodebuild, xcrun and pgrep: a machine too busy
/// to answer takes nothing from what the tests came to. One test asks the system itself of a real crash.

/// Builds a bundle of one test, or of two where the file `lists-lands` is there, lists them, and ends its run with 0, a record left and, where the file `crashed` is there,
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
        also=
        [ ! -e "$state/lists-lands" ] || also=', {"identifier": "KiteTests/lands()"}'
        echo '{"errors": [], "values": [{"enabledTests": [{"identifier": "KiteTests/flies()"}'"$also"'], "disabledTests": []}]}' >"$word"
        exit ;;
      *.xcresult)
        mkdir "$word"
        echo "what each test came to" >"$word/record"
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
  /// Where the gate stopped, as it tells the program that started it.
  let stopped: String

  /// Whether `words` stand after the line that says how many tests ran.
  func says(_ words: String) -> Bool {
    guard let line = text.range(of: testsRan) else { return false }
    return text[line.upperBound...].contains(words)
  }
}

/// A repository of one "xcodebuild-test", and in it the folder `state` of the stand-ins, `programs` by their names, and of
/// the files `planted` for them.
private func inTheKitesRepository<Result>(
  programs: [String: String], planted: [String: String], and moreSteps: String = "",
  _ work: (_ folder: String, _ state: String) throws -> Result
) throws -> Result {
  try inRepository([
    "Tests/a.swift": "a", ".gitignore": "dd/\nstate/\n",
    "one-gate.json": """
    {"systems": ["macOS"], "parts": [{"part": "p", "steps": [{"step": "tests", "reads": ["Tests"], "xcodebuild-test": {
      "project": "Kite.xcodeproj", "scheme": "Kite", "destination": "platform=macOS", "derived-data": "dd"}}\(moreSteps)]}]}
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
private func run(
  _ planted: [String: String], seconds: Seconds = Seconds(), and moreSteps: String = ""
) throws -> Ran {
  try inTheKitesRepository(
    programs: ["xcodebuild": xcodebuild, "xcrun": xcrun, "pgrep": pgrep],
    planted: ["asked": "", "reports/.keep": ""].merging(planted) { $1 }, and: moreSteps
  ) { folder, state in
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let (end, text) = try attempt(
      [
        // by env, as no program is started with the variable by its starter's environment
        "env", "ONE_GATE_STOPPED=\(state)/stopped",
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
      record: record.flatMap { try? String(contentsOfFile: "\($0)/record", encoding: .utf8) },
      stopped: (try? String(contentsOfFile: "\(state)/stopped", encoding: .utf8)) ?? "")
  }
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
  // the one that never answers may be ended before it has written what it was asked
  if seconds == secondsUntilATestGivesUp {
    #expect(ran.asked == "-x ReportCrashService\n-x ReportCrashService\n")
  }
  #expect(
    ran.says(
      "tests: pgrep -x ReportCrashService, asked whether macOS was still writing the report of a crash, gave no answer ("
        + why), "\(ran.text)")
  #expect(
    ran.says(
      "): whether a process of these tests crashed as it exited after the last report is not known, and the reports "
        + "that are there are read\n"), "\(ran.text)")
}

/// A report still being written as the tests begin is of a crash before them, though it be of the same bundle, as where
/// two entries share a build.
@Test func aReportOfACrashBeforeTheTestsIsWaitedForAndIsNoneOfTheirs() throws {
  let ran = try run([
    // written once it is asked, before the tests begin, and there from then on
    "pgrep-does":
      #"[ -e "$state/reports/late.ips" ] || { echo "$(cat "$state/late")" >"$state/reports/late.ips"; exit 0; }"#,
    "late": report(of: "KiteTests", ownIdentifier),
  ])
  #expect(ran.end == .exited(0), "\(ran.text)")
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

/// What stands in the tests' own bundle, as the stand-in of dwarfdump prints it.
private let ownIdentifier = "44bc71dd-0c9e-353e-a260-403979b6ccd2"

/// A report as macOS writes one, of a process named xctest that ran the tests of `program` and crashed in `symbol`, on the
/// second of its threads.
private func report(
  of program: String = "OtherTests", _ identifier: String = "0f0ee4b2-1b5e-3b1d-9c1a-0a53e1d6d0c5",
  in symbol: String = "steps(on:)", process: String = "xctest"
) -> String {
  """
  {"app_name":"\(process)","bug_type":"309","name":"\(process)"}
  {
    "captureTime" : "2126-12-24 14:01:01.6116 +0800",
    "procName" : "\(process)",
    "faultingThread" : 1,
    "threads" : [{"id":1,"frames":[{"imageOffset":3104,"symbol":"waits(for:)","imageIndex":2}]},
      {"id":2,"triggered":true,"frames":[{"imageOffset":8,"imageIndex":2},{"imageOffset":4,"symbol":"\(symbol)","imageIndex":1}]}],
    "usedImages" : [
      {"name":"\(process)","path":"/Applications/Xcode.app/*/\(process)","uuid":"4781697b-5ab5-3cae-8b8b-06d6a7da2d07"},
      {"name":"\(program)","path":"/Users/USER/*/\(program)","uuid":"\(identifier)"},
      {"name":"libsystem_c.dylib","path":"/usr/lib/system/libsystem_c.dylib","uuid":"7b6dca0c-d1b5-3bf8-8782-aa82e1aae770"}]
  }
  """
}

/// What XCTest fails a test by for a crash in `symbol`.
private func crash(in symbol: String = "steps(on:)") -> String {
  "Critical process xctest crashed in \(symbol)"
}

/// Runs the tests, of which each named in `failures` fails by the texts it is given and the others pass, while macOS writes
/// `reports`, each a file by its name.
private func runOfTestsThatFail(
  _ failures: [String: [String]], reports: [String: String], adding more: [String: String] = [:],
  seconds: Seconds = Seconds(), and moreSteps: String = ""
) throws -> Ran {
  let cases = ["flies()", "lands()"].map { test in
    let texts = (failures[test] ?? []).map { #"{"name": "\#($0)", "nodeType": "Failure Message"}"# }
    let result = texts.isEmpty ? "Passed" : "Failed"
    return
      #"{"name": "\#(test)", "nodeType": "Test Case", "nodeIdentifier": "\#(test)", "result": "\#(result)", "children": [\#(texts.joined(separator: ", "))]}"#
  }
  let written = Dictionary(uniqueKeysWithValues: reports.map { ("written/\($0.key)", $0.value) })
  return try run(
    [
      "lists-lands": "",
      "record.json":
        #"{"testNodes": [{"name": "KiteTests", "nodeType": "UI test bundle", "children": [\#(cases.joined(separator: ", "))]}]}"#,
      "xcresulttool-does": #"cat "$state/record.json"; exit"#, "written/.keep": "",
      "run-does":
        #"cp "$state/written/"* "$state/reports/" 2>&-; echo "** TEST EXECUTE FAILED **"; exit 65"#,
    ].merging(written) { $1 }.merging(more) { $1 }, seconds: seconds, and: moreSteps)
}

private let first = "xctest-2126-12-24-140101.ips"
private let second = "xctest-2126-12-24-140101.123.ips"
private let nothingIsToBeMended =
  "nothing in this repository is to be mended for it, run it again"

/// Which run stopped so is told to the program that started it too, by which an unattended one notes no failure of the
/// commit, and nothing that is told there names the report or the program.
@Test(arguments: [
  (["flies()": [crash()]], [first: report()], ["OtherTests (/REPORTS/\(first))"]),
  (
    ["flies()": [crash()], "lands()": [crash(in: "parse(_:)")]],
    [first: report(), second: report(of: "MoreTests", in: "parse(_:)")],
    ["OtherTests (/REPORTS/\(first))", "MoreTests (/REPORTS/\(second))"]
  ),
])
func aUITestThatFailedForTheCrashOfAnotherRepositorysTestsAsksForNoMend(
  failures: [String: [String]], reports: [String: String], whose: [String]
) throws {
  let ran = try runOfTestsThatFail(failures, reports: reports)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains("xcodebuild ended with exit status 65, as "), "\(ran.text)")
  #expect(
    ran.text.contains(", which this run did not build: \(nothingIsToBeMended)"), "\(ran.text)")
  #expect(!ran.text.contains("mend what the lines above say"), "\(ran.text)")
  for test in failures.keys { #expect(ran.text.contains("KiteTests/\(test)"), "\(ran.text)") }
  for one in whose {
    #expect(ran.text.contains(one.replacing("/REPORTS", with: ran.reports)), "\(ran.text)")
  }
  #expect(ran.stopped.contains(#""isOfAnothersCrash":true"#), "\(ran.stopped)")
  #expect(!ran.stopped.contains("xctest"), "\(ran.stopped)")
  #expect(!ran.stopped.contains("OtherTests"), "\(ran.stopped)")
}

/// A plan that runs a failed test again passes by the next try, and xcodebuild ends with 0 then.
@Test func aTestThatFailedATryForAnothersCrashAndPassedAnotherIsToldSoToo() throws {
  let record = """
    {"testNodes": [{"name": "KiteTests", "nodeType": "UI test bundle", "children": [
      {"name": "flies()", "nodeType": "Test Case", "nodeIdentifier": "flies()", "result": "Passed", "children": [
        {"name": "First Run", "nodeType": "Repetition", "result": "Failed", "children": [
          {"name": "\(crash())", "nodeType": "Failure Message"}]},
        {"name": "Retry 1", "nodeType": "Repetition", "result": "Passed"}]}]}]}
    """
  func ran(_ text: String) throws -> Ran {
    try run([
      "record.json": text, "xcresulttool-does": #"cat "$state/record.json"; exit"#,
      "written.ips": report(), "run-does": #"cp "$state/written.ips" "$state/reports/\#(first)""#,
    ])
  }
  let forTheCrash = try ran(record)
  #expect(forTheCrash.end == .exited(1), "\(forTheCrash.text)")
  #expect(forTheCrash.text.contains(nothingIsToBeMended), "\(forTheCrash.text)")
  #expect(forTheCrash.stopped.contains(#""isOfAnothersCrash":true"#), "\(forTheCrash.stopped)")
  let forItself = try ran(record.replacing(crash(), with: "Kite.swift:3: XCTAssertTrue failed"))
  #expect(forItself.end == .exited(1), "\(forItself.text)")
  #expect(!forItself.text.contains(nothingIsToBeMended), "\(forItself.text)")
}

/// The app under test is this repository's, though its report names no bundle of tests.
@Test func aCrashOfAnAppThisRunBuiltIsNotToldAsAnothers() throws {
  let ran = try runOfTestsThatFail(
    ["flies()": ["Critical process Kite crashed in steps(on:)"]],
    reports: ["Kite-2126-12-24-140101.ips": report(of: "Kite.debug.dylib", process: "Kite")],
    adding: ["build-does": buildsAnApp])
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains("as this run built an app whose program is named Kite; those written"),
    "\(ran.text)")
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
}

/// A step that rests on it did not run for that crash alone, and one that failed itself is the commit's to mend.
@Test(arguments: [
  (#""needs": ["tests"], "run": ["true"]"#, "after not run, as tests failed", true),
  (#""tested-by": ["tests"], "run": ["true"]"#, "after not run, as tests failed", true),
  (#""run": ["false"]"#, "after failed after ", false),
])
func aStepAfterOneThatFailedForAnothersCrash(does: String, said: String, isOfAnothersCrash: Bool)
  throws
{
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report()],
    and: #", {"step": "after", "always-runs": true, "fix": "f", \#(does)}"#)
  #expect(ran.text.contains(said), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":\#(isOfAnothersCrash)"#), "\(ran.stopped)")
}

/// Whatever else may be, the step fails as it did, and what is known of the crash is said beside it.
@Test(
  arguments: [
    (
      "the run's own", ["flies()": [crash()]], [first: report(of: "KiteTests", ownIdentifier)],
      ["it was a crash of these tests' own bundle, to be mended by the stack in macOS's report: "]
    ),
    (
      "both", ["flies()": [crash()]],
      [first: report(), second: report(of: "KiteTests", ownIdentifier, in: "waits()")],
      [
        "it was a crash of these tests' own bundle, to be mended by the stack in macOS's report: /REPORTS/\(second)"
      ]
    ),
    (
      "no report", ["flies()": [crash()]], [:],
      [
        "it is not known whose crash it was",
        "macOS wrote none of a process named xctest since the run began",
      ]
    ),
    (
      "a report whose symbol is another", ["flies()": [crash()]], [first: report(in: "parse(_:)")],
      [
        "it is not known whose crash it was", "in steps(on:) that failed KiteTests/flies()",
        "began: /REPORTS/\(first)",
      ]
    ),
    (
      "a symbol of a thread that did not crash", ["flies()": [crash(in: "waits(for:)")]],
      [first: report()],
      ["it is not known whose crash it was", "began: /REPORTS/\(first)"]
    ),
    (
      "a report of a process of another name", ["flies()": [crash()]],
      ["Kite-2126-12-24-140101.ips": report(process: "Kite")],
      [
        "it is not known whose crash it was",
        "macOS wrote none of a process named xctest since the run began",
      ]
    ),
    (
      "another's, and the run's own in a process of another name", ["flies()": [crash()]],
      [
        first: report(),
        "Kite-2126-12-24-140101.ips": report(of: "KiteTests", ownIdentifier, process: "Kite"),
      ],
      [
        "it was a crash of these tests' own bundle, to be mended by the stack in macOS's report: "
          + "/REPORTS/Kite-2126-12-24-140101.ips"
      ]
    ),
    (
      "a report that names no program of tests", ["flies()": [crash()]],
      [first: report(of: "xctest")],
      ["it is not known whose crash it was", "began: /REPORTS/\(first)"]
    ),
    (
      "two failed tests and one report", ["flies()": [crash()], "lands()": [crash()]],
      [first: report()],
      [
        "it is not known whose crash it was", "that failed KiteTests/lands()",
        "began: /REPORTS/\(first)",
      ]
    ),
    (
      "a report that is cut short", ["flies()": [crash()]], [first: "{}"],
      [
        "it is not known whose crash it was", "\(first) cannot be read: ",
        "began: /REPORTS/\(first)",
      ]
    ),
    (
      "an assertion of another test",
      ["flies()": [crash()], "lands()": ["Kite.swift:3: XCTAssertTrue failed"]],
      [first: report()],
      [
        "mend what the lines above say; beside that, KiteTests/flies() failed as xctest crashed",
        "OtherTests (/REPORTS/\(first))",
      ]
    ),
    (
      "an assertion of the same test",
      ["flies()": [crash(), "Kite.swift:3: XCTAssertTrue failed"]],
      [first: report()],
      ["mend what the lines above say; beside that, KiteTests/flies() failed as xctest crashed"]
    ),
  ] as [(String, [String: [String]], [String: String], [String])])
func aUITestThatFailedForACrashThatMayBeItsOwnOrBesideAnotherFailureStaysAFailureOfTheStep(
  what: String, failures: [String: [String]], reports: [String: String], said: [String]
) throws {
  let ran = try runOfTestsThatFail(failures, reports: reports)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains("xcodebuild ended with exit status 65: mend what the lines above say; "),
    "\(ran.text)")
  for words in said {
    #expect(ran.text.contains(words.replacing("/REPORTS", with: ran.reports)), "\(ran.text)")
  }
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":false"#), "\(ran.stopped)")
}

/// A report may be missing then, one of this run's own tests among them.
@Test(arguments: [
  (["pgrep-does": "exit 0"], "macOS was still writing the report of a crash after 1 s"),
  (
    ["pgrep-does": "exit 3"],
    "asked whether macOS was still writing the report of a crash, gave no answer"
  ),
  (
    ["dwarfdump-does": "exit 1"],
    "xcrun dwarfdump --uuid, by which a report is told to be of these tests or not, "
  ),
  (
    // as many as macOS keeps, with the one of the crash
    [
      "run-does":
        #"for i in $(seq 100001 100024); do : >"$state/reports/xctest-2126-12-24-$i.ips"; done; cp "$state/written/"* "$state/reports/"; exit 65"#
    ],
    "/reports holds 25 reports of crashes of xctest, and macOS keeps 25 of one name (rm \""
  ),
  (
    // the one of the crash found no room, and another's of before was dated anew for it
    [
      "reports/xctest-2025-12-24-140101.ips": report(of: "MoreTests", in: "parse(_:)"),
      "run-does":
        #"touch "$state/reports/"*; cp "$state/written/"* "$state/reports/"; exit 65"#,
    ],
    "as macOS may have written no report of it, as it dated an old one anew, "
  ),
])
func aCrashOfWhichAReportMayBeMissingIsNotToldAsAnothers(more: [String: String], why: String) throws
{
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report()], adding: more,
    seconds: Seconds(forAReport: 1))
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains("it is not known whose crash it was, as "), "\(ran.text)")
  #expect(ran.text.contains(why), "\(ran.text)")
  #expect(ran.text.contains("those written since the run began: "), "\(ran.text)")
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":false"#), "\(ran.stopped)")
}

/// What a build does that puts the tests in an app that hosts them.
private let buildsAnApp = """
  mkdir -p dd/Build/Products/Kite.app/PlugIns
  mv dd/Build/Products/KiteTests.xctest dd/Build/Products/Kite.app/PlugIns
  sed s/KiteTests/Kite/ "$state/Info.plist" >dd/Build/Products/Kite.app/Info.plist
  cp "$0" dd/Build/Products/Kite.app/Kite
  """

/// `count` reports of crashes of before the run, by their names.
private func kept(_ count: Int, of process: String) -> [String: String] {
  Dictionary(
    uniqueKeysWithValues: (100_000..<100_000 + count).map {
      ("reports/\(process)-2025-12-24-\($0).ips", report(process: process))
    })
}

/// macOS keeps a number of reports of one name, and has no room for one more: the step passes, as that tells of no crash,
/// and says that it would have seen none.
@Test(arguments: [("xctest", [:]), ("Kite", ["build-does": buildsAnApp])])
func aFolderWithNoRoomForTheReportOfACrashIsSaidBesideThePass(
  process: String, planted: [String: String]
) throws {
  let full = try run(planted.merging(kept(25, of: process)) { $1 })
  #expect(full.end == .exited(0), "\(full.text)")
  #expect(
    full.says(
      "tests: \(full.reports) holds 25 reports of crashes of \(process), and macOS keeps 25 of one name "
        + "(rm \"\(full.reports)/\(process)-\"[0-9][0-9][0-9][0-9]-*.ips makes room): whether a process of these tests crashed as it exited "
        + "is not known, as its report may not have been written\n"), "\(full.text)")
  for others in [kept(24, of: process), kept(25, of: "Swallow")] {
    let ran = try run(planted.merging(others) { $1 })
    #expect(ran.end == .exited(0), "\(ran.text)")
    #expect(!ran.text.contains("is not known"), "\(ran.text)")
  }
}

/// For a crash that macOS has no room for it may date an old report of the same crash anew. That is no report of a crash
/// of now, though it be of these tests' bundle, and it tells that there was one.
@Test(arguments: ["0f0ee4b2-1b5e-3b1d-9c1a-0a53e1d6d0c5", ownIdentifier])
func aReportOfBeforeThatMacOSDatedAnewTellsOfACrashWithNone(identifier: String) throws {
  let old = "xctest-2025-12-24-140101.ips"
  let dated = [
    old: report(of: "KiteTests", identifier),
    "Swallow-2025-12-24-140101.ips": report(process: "Swallow"),
  ]
  func ran(with names: [String]) throws -> Ran {
    try run(
      [
        "run-does": names.map { #"touch "$state/reports/\#($0)""# }.joined(separator: "\n")
      ].merging(dated.map { ("reports/\($0.key)", $0.value) }) { $1 })
  }
  let anothers = try ran(with: ["Swallow-2025-12-24-140101.ips"])
  #expect(anothers.end == .exited(0), "\(anothers.text)")
  let ran = try ran(with: Array(dated.keys))
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says(
      "every test passed, but a process that held them may have crashed as it exited: since they began macOS had a crash of "
        + "a process named xctest, and it may have written no report of it, as it dated an old one anew, which it does once "
        + "it keeps 25 of one name: \(ran.reports)/\(old)\n"), "\(ran.text)")
  #expect(
    ran.says("run it again: rm \"\(ran.reports)/xctest-\"[0-9][0-9][0-9][0-9]-*.ips"), "\(ran.text)"
  )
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

  /// Whether this process may delete no file of `folder`, which is there, as in a sandbox that shows it alone.
  private func mayNotWrite(_ folder: String) -> Bool {
    let files = FileManager.default
    return files.fileExists(atPath: folder) && !files.isWritableFile(atPath: folder)
  }

  /// The reports in `folder` of crashes of `crasher`.
  private func reportsOfTheCrasher(in folder: String) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder)
      .filter { $0.hasPrefix("\(crasher)-") && $0.hasSuffix(".ips") }.map { "\(folder)/\($0)" }
  }

  /// The crash, its report and dwarfdump are the system's, and the program is one-gate itself, which looks in the user's
  /// own folder of reports where no CFFIXED_USER_HOME names another home. The stand-in of xcodebuild ends once the report
  /// is there, so what one-gate does while macOS still writes one is not held here. Where the report could not be seen or
  /// not be deleted nothing is crashed, as it would stay, and macOS keeps some 25 of a name.
  @Test(
    .disabled(
      if: try mayNotRead(folderOfReports()),
      """
      this process may not read ~\(NSUserName())/Library/Logs/DiagnosticReports, where macOS writes the reports of \
      crashes, as in a sandbox that hides it: a run outside a sandbox runs this test
      """),
    .disabled(
      if: try mayNotWrite(folderOfReports()),
      """
      this process may read ~\(NSUserName())/Library/Logs/DiagnosticReports, where macOS writes the reports of crashes, \
      and delete none there, as in a sandbox that shows it alone, so the report this test makes would stay: a run outside \
      a sandbox runs this test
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
        [ -s "$state/uuid" ] || { echo "dwarfdump named no UUID of \(bundle)"; exit 9; }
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
        why none came, delete them (rm "\(folderOfReports)/\(crasher)-"*.ips) and run this again. Or macOS wrote it to \
        /Library/Logs/DiagnosticReports, as it does for a process that asked for no report: look for \(crasher)-*.ips there
        """)
      #expect(
        crashed.text.asOneLog.contains("names: \(reports.joined(separator: ", "))"),
        "\(crashed.text.asOneLog)")
    }
  }
#endif
