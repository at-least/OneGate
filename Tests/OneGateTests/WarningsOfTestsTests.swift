import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// As swift test printed them on Linux, by Swift 6.4.3.
@Test func eachWarningIsReadWithItsTestItsPlaceAndItsWords() {
  #expect(
    swiftTestsWarnings(
      """
      ◇ Test one() started.
      ⚠︎ Test one() recorded a warning at WarnTests.swift:5:32: Issue recorded
      ↳ one warning
      ⚠︎ Test bare() recorded a warning at WarnTests.swift:12:33: Issue recorded
      a line the test printed
      ⚠︎ Test broken() recorded a warning at WarnTests.swift:11:35: Issue recorded
      ↳ its first line
        
        its second line
      another printed
      ◇ Test case passing 1 argument n → 1 to cases(n:) started.
      ⚠︎ Test cases(n:) recorded a warning with 1 argument n → 1 at WarnTests.swift:10:59: Issue recorded
      ↳ of the case 1
      ⚠︎ Test "a "display" name" recorded a warning at WarnTests.swift:15:60: Issue recorded
      ↳ of a display name
      ⚠︎ Suite "a suite" recorded a warning at More.swift:4:186: Issue recorded
      ↳ of its scope
      ⚠︎ Test downgraded() recorded a warning at More.swift:9:101: Expectation failed: 1 == 2
      ↳ said
        more
      ↳ 1 == 2 → false
      printed with no newline⚠︎ Test late() recorded a warning at More.swift:20:1: Issue recorded
      ↳ behind it
      ━ Test known() recorded a known issue at WarnTests.swift:17:51: Issue recorded
      ↳ a known warning
      ✔ Test one() passed after 0.004 seconds with 1 warning.
      """) == [
        "one() at WarnTests.swift:5:32:\none warning",
        "bare() at WarnTests.swift:12:33: Issue recorded",
        "broken() at WarnTests.swift:11:35:\nits first line\n\nits second line",
        "cases(n:) with 1 argument n → 1 at WarnTests.swift:10:59:\nof the case 1",
        "\"a \"display\" name\" at WarnTests.swift:15:60:\nof a display name",
        "Suite \"a suite\" at More.swift:4:186:\nof its scope",
        "downgraded() at More.swift:9:101: Expectation failed: 1 == 2\nsaid\nmore\n1 == 2 → false",
        "late() at More.swift:20:1:\nbehind it",
      ])
}

/// An argument's text and an error's description are written with their line ends as they are.
@Test func aWarningWhoseLineHoldsLineEndsIsReadWhole() {
  #expect(
    swiftTestsWarnings(
      """
      ⚠︎ Test argued(text:) recorded a warning with 1 argument text → "x
      y" at More.swift:8:104: Issue recorded
      ↳ argued
      ⚠︎ Test broke() recorded a warning at More.swift:9:2: Caught error: it broke
      and there
      ↳ a comment
      ⚠︎ Test cut() recorded a warning at More.swift:9:2: Caught error: it broke
      what may be its second line
      ✔ Test cut() passed after 0.001 seconds with 1 warning.
      """) == [
        "argued(text:) with 1 argument text → \"x\ny\" at More.swift:8:104:\nargued",
        "broke() at More.swift:9:2: Caught error: it broke\nand there\na comment",
        "cut() at More.swift:9:2: Caught error: it broke … (its first line: it may go on in the lines printed after it)",
      ])
}

@Test func aWarningThatAnotherIssueQuotesIsNone() {
  let warning = "⚠︎ Test one() recorded a warning at A.swift:1:1: Issue recorded"
  #expect(
    swiftTestsWarnings(
      """
      ✘ Test check() recorded an issue at T.swift:1:1: Expectation failed: read("\(warning)")
      ↳ \(warning)
        \(warning)
        ↳ words
      ✘ Test "a name" recorded an issue at T.swift:1:1: read(\(warning))
      """) == [])
  // the words of a warning may be another's lines
  #expect(
    swiftTestsWarnings(
      """
      ⚠︎ Test quotes() recorded a warning at B.swift:7:43: Issue recorded
      ↳ \(warning)
        \(warning)
      """
    ).count == 1)
}

@Test func warningsAreToldOneToALineAfterTheirCount() {
  #expect(
    saidOfWarnings(
      in: """
        ⚠︎ Test broken() recorded a warning at A.swift:11:35: Issue recorded
        ↳ its first line
          its second line
        ✔ Test run with 1 test in 0 suites passed after 0.001 seconds with 1 warning.
        """) == [
        "its tests recorded 1 warning",
        "warning: broken() at A.swift:11:35: its first line its second line",
      ])
  #expect(
    saidOfWarnings(in: "✔ Test run with 1 test in 0 suites passed after 0.001 seconds.") == [])
}

private func recorded(_ words: String) -> String {
  "⚠︎ Test a() recorded a warning at A.swift:1:1: Issue recorded\n↳ \(words)\n"
}

@Test func whatIsLeftOutOfManyOrLongWarningsIsSaidAndKeptWhole() throws {
  try inFolder { folder in
    func said(_ output: String) throws -> (first: String, warnings: [String], whole: String) {
      let said = saidOfWarnings(in: output, keptIn: folder)
      let first = try #require(said.first)
      let file = try #require(first.firstMatch(of: /all it printed: (\S+)$/), "\(first)").1
      return (
        first, Array(said.dropFirst()), try String(contentsOfFile: String(file), encoding: .utf8)
      )
    }
    let many = (1...warningsTold + 3).map { recorded("number \($0).") }.joined()
    let ofMany = try said(many)
    #expect(
      ofMany.first.hasPrefix(
        "its tests recorded \(warningsTold + 3) warnings, of which are left out here: 3 past the first \(warningsTold); "
      ), "\(ofMany.first)")
    #expect(ofMany.warnings.count == warningsTold)
    #expect(ofMany.warnings.last == "warning: a() at A.swift:1:1: number \(warningsTold).")
    #expect(ofMany.whole.contains("number \(warningsTold + 3)."))

    let long = try said(recorded(String(repeating: "x", count: charactersOfAWarningTold) + "end"))
    #expect(long.first.contains("the end of 1 longer than \(charactersOfAWarningTold) characters"))
    #expect(long.warnings.first?.hasSuffix("x…") == true)
    #expect(long.whole.contains("xend"))

    // the count of the run's last line, where SwiftPM wrote into the middle of a warning's
    let cut = try said(
      "\(recorded("read"))⚠︎ Test b() recwarning: deprecated\norded a warning at A.swift:2:1: Issue recorded\n"
        + "✘ Test run with 2 tests in 0 suites failed after 0.1 seconds with 3 issues (including 2 warnings)."
    )
    #expect(cut.first.contains("its tests recorded 2 warnings"), "\(cut.first)")
    #expect(cut.first.contains("1 that the run counts and whose words were not found"))
    #expect(cut.warnings == ["warning: a() at A.swift:1:1: read"])
  }
}

/// Its output is told by the refusal alone, as nothing of it comes back to the step.
@Test func aRunEndedAsSilentTellsItsWarnings() {
  let refused = #expect(throws: Refused.self) {
    try attempt(
      ["sh", "-c", "printf '%s' \"$1\"; exec sleep 900", "sh", recorded("before it hung")], in: "/",
      environment: [:], stoppingAfter: 60, orSilentFor: 1, fix: "mend it", asItHangs: nil)
  }
  let said = refused?.description ?? ""
  #expect(
    said.hasSuffix(
      "\nits tests recorded 1 warning\nwarning: a() at A.swift:1:1: before it hung"), "\(said)")
}

/// A key is masked before a warning is cut and before its lines are joined.
@Test func aKeyInAWarningIsToldByItsKind() throws {
  try inFolder { folder in
    let filler = String(repeating: "x", count: charactersOfAWarningTold - 40)
    let body = String(repeating: "Ab1", count: 21)
    let begin = "-----BEGIN PRIVATE " + "KEY-----"
    let end = "-----END PRIVATE " + "KEY-----"
    let said = saidOfWarnings(
      in: recorded("the token \(madeUpToken)") + recorded("\(filler) \(madeUpToken)")
        + recorded("\(begin)\n  \(body)\n  \(body)\n  \(end)"), keptIn: folder)
    #expect(said.count == 4)
    #expect(!said.contains(where: showsAnyOfTheToken), "\(said)")
    #expect(said[1] == "warning: a() at A.swift:1:1: the token <a GitHub token>")
    #expect(said[3] == "warning: a() at A.swift:1:1: <a private key in PEM>", "\(said[3])")
  }
}

/// A warning has the lines of its own, and is no part of the issue printed before it.
@Test func theDescriptionOfAnIssueEndsAtAWarning() {
  let printed =
    ["✘ Test fails() recorded an issue at A.swift:1:1: Caught error: it broke", "and there"]
    + ["⚠︎ Test one() recorded a warning at A.swift:2:1: Issue recorded"]
    + (1...30).map { "a line \($0)" }
  let told = why(printed.joined(separator: "\n"))
  #expect(told.contains("and there"))
  #expect(!told.contains("recorded a warning"), "\(told)")
}

@Test(arguments: [
  "with 3 warnings", "with 1 warning and 2 known issues", "with 1 known issue",
  "with 4 issues (including 2 warnings)", "with 4 issues (including 1 warning and 1 known issue)",
])
func theLastLineOfARunWithWarningsIsReadWholeWhereItWasCut(end: String) {
  let output = """
    ✔ Test run with 12 testswarning: '--build-system native' has been deprecated.
     in 3 suites passed after 4.5 seconds \(end).
    """
  #expect(swiftTestsPassed(output, counts: [12]))
}

/// Of a step of OneGate's own words for swift test, and of one whose words start it. A pass keeps no warning, so a run that
/// skips the step by it tells none.
@Test func theWarningsOfAStepsTestsAreToldWhereItPassesAndWhereItFails() throws {
  try inRepository([
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "P", targets: [.testTarget(name: "ATests"), .testTarget(name: "BTests")])

    """,
    "Tests/ATests/A.swift": """
    import Testing

    @Test func quiet() {}
    @Test func broken() { Issue.record("its first line\\nits second line", severity: .warning) }
    @Test(arguments: [1, 2]) func cases(n: Int) { Issue.record("of the case \\(n)", severity: .warning) }

    """,
    "Tests/BTests/B.swift": "import Testing\n\n@Test func none() {}\n",
    ".gitignore": ".build/\n",
    descriptionFile: """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "mend the errors", "reads": ["Package.swift", "Tests"]}],
      "steps": [
        {"step": "a", "swift-test": {"package": ".", "targets": ["ATests"]}, "reads-its-sources": true},
        {"step": "b", "swift-test": {"package": ".", "targets": ["BTests"]}, "reads-its-sources": true},
        {"step": "own", "run": ["swift", "test", "--skip-build"], "fix": "mend it", "reads": ["Package.swift", "Tests"]}
      ]}]}

    """,
  ]) { folder in
    func run() throws -> (status: Int32, said: [String]) {
      let made = try description(
        reading: Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(descriptionFile)")),
        files: Repository(holding: folder).files())
      var said: [String] = []
      let status = runGate(made.gateParts(), repository: folder, run: .changed) {
        said.append("\($0)")
      }
      return (status, said)
    }
    func tellsEachWarning(_ said: [String]) {
      for step in ["a", "own"] {
        for line in [
          "its tests recorded 3 warnings",
          "warning: broken() at A.swift:4:35: its first line its second line",
          "warning: cases(n:) with 1 argument n → 1 at A.swift:5:59: of the case 1",
          "warning: cases(n:) with 1 argument n → 2 at A.swift:5:59: of the case 2",
        ] {
          #expect(
            said.count { $0.contains("\"p: \(step): \(line)\"") } == 1, "\(step): \(line)\n\(said)")
        }
      }
    }
    let passed = try run()
    #expect(passed.status == 0, "\(passed.said)")
    tellsEachWarning(passed.said)
    #expect(
      passed.said.contains { $0.contains("p: b: its output holds no warning of its tests") },
      "\(passed.said)")

    let skipped = try run()
    #expect(skipped.status == 0, "\(skipped.said)")
    #expect(!skipped.said.contains { $0.contains("warning") }, "\(skipped.said)")

    try write(
      ["Tests/ATests/Fails.swift": "import Testing\n\n@Test func fails() { #expect(1 == 2) }\n"],
      in: folder)
    let failed = try run()
    #expect(failed.status == 1, "\(failed.said)")
    #expect(failed.said.contains { $0.contains("p: a failed") }, "\(failed.said)")
    tellsEachWarning(failed.said)
  }
}
