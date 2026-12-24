import Foundation
import Testing

@testable import OneGate
@testable import OneGateSteps

private func saidOfTheSkipped(in output: String) -> String {
  saidSkipped(swiftTestsSkipped(output), noReason: noReasonGiven)
}

/// Swift Testing writes a reason between quotes, with the quotes and the line ends it holds as they are.
@Test func theReasonsSwiftTestingGivesStandAfterTheNames() {
  #expect(
    saidOfTheSkipped(
      in: """
        ◇ Test run started.
        ➜ Suite S skipped: "one for all"
        ➜ Test one() skipped: "one for all"
        ➜ Test none() skipped.
        ➜ Test quotes() skipped: "say "no" to: "it""
        ➜ Test two(n:) skipped: "one for all"
        ➜ Test empty() skipped: ""
        ◇ Test passes() started.
        ✔ Test passes() passed after 0.001 seconds.
        """)
      == ", 5 of them skipped: one(), two(n:) (the reason given: one for all); none(), empty() (no reason was given); "
      + "quotes() (the reason given: say \"no\" to: \"it\")")
  #expect(saidOfTheSkipped(in: "✔ Test passes() passed after 0.001 seconds.") == "")
}

/// Its end is told by its quotes; where it cannot be told, what is said is not said to be the whole of it.
@Test func aReasonOfSeveralLinesIsSaidOnOne() {
  let mayGoOn = " … (its first line: it may go on in the lines printed after it)"
  #expect(
    swiftTestsSkipped(
      """
      ➜ Test lines() skipped: "it needs "docker"
        and "compose",
      started first"
      ➜ Test wide() skipped: "a screen 5" wide"
      ➜ Test cut() skipped: "one whose end is not there
      ✔ Test passes() passed after 0.001 seconds.
      a line that ends with a quote"
      /p/K.swift:18: X.testLines : Test skipped - first
      second
      Test Case 'X.testLines' skipped (0.101 seconds)
      """) == [
        SkippedTest(name: "lines()", reason: "it needs \"docker\" and \"compose\", started first"),
        SkippedTest(name: "wide()", reason: "a screen 5\" wide"),
        SkippedTest(name: "cut()", reason: "one whose end is not there\(mayGoOn)"),
        SkippedTest(name: "X.testLines", reason: "first\(mayGoOn)"),
      ])
}

/// A display name may hold the words a skip is told by.
@Test func aNameThatHoldsTheWordsOfASkipIsToldFromItsReason() {
  #expect(
    swiftTestsSkipped(
      """
      ➜ Test "a name skipped: "b"" skipped: "why"
      ➜ Test "ends (b) skipped" skipped: "it is skipped: "so""
      ✘ Test check() recorded an issue at T.swift:1:1: Expectation failed: read("➜ Test a() skipped.")
      """) == [
        SkippedTest(name: "\"a name skipped: \"b\"\"", reason: "why"),
        SkippedTest(name: "\"ends (b) skipped\"", reason: "it is skipped: \"so\""),
      ])
}

/// The first line of a reason may end as the line of a test that started, or of one that ended, does.
@Test func aSkipWhoseReasonReadsLikeAnotherLineIsOneAllTheSame() {
  let output = """
    ➜ Test started() skipped: "the server has not started.
    and will not"
    ➜ Test passed() skipped: "it passed after 0.500 seconds.
    and then hung"
    """
  #expect(
    swiftTestsSkipped(output) == [
      SkippedTest(name: "started()", reason: "the server has not started. and will not"),
      SkippedTest(name: "passed()", reason: "it passed after 0.500 seconds. and then hung"),
    ])
  #expect(testsStartedAndNotEnded(output) == [])
}

/// `Test.cancel` ends a test as one that is left out, after it started; the run counts it as passed.
@Test func aTestThatCancelledItselfIsOneSkippedAndHasEnded() {
  let output = """
    ◇ Test bare() started.
    ◇ Test why() started.
    ➜ Test bare() was cancelled after 0.001 seconds.
    ➜ Test why() was cancelled after 0.001 seconds: "no server"
    ◇ Test warned() started.
    ◇ Test known() started.
    ◇ Test "ends (b) with 1 issue: "z"" started.
    ➜ Test warned() was cancelled after 0.001 seconds with 1 warning.
    ➜ Test known() was cancelled after 0.001 seconds with 2 warnings and 1 known issue: "no "server""
    ➜ Test "ends (b) with 1 issue: "z"" was cancelled after 0.001 seconds with 1 known issue: "why"
    """
  #expect(
    swiftTestsSkipped(output) == [
      SkippedTest(name: "bare()", reason: nil),
      SkippedTest(name: "why()", reason: "no server"),
      SkippedTest(name: "warned()", reason: nil),
      SkippedTest(name: "known()", reason: "no \"server\""),
      SkippedTest(name: "\"ends (b) with 1 issue: \"z\"\"", reason: "why"),
    ])
  #expect(testsStartedAndNotEnded(output) == [])
}

/// As XCTest prints them on Linux, and the last on macOS: the reason on a line before the one that ends the test.
@Test func theReasonsXCTestGivesStandAfterTheNames() {
  #expect(
    saidOfTheSkipped(
      in: """
        Test Case 'X.testAway' started at 2026-12-24 02:13:51.798
        /p/Tests/K.swift:14: X.testAway : Test skipped - no "server" - here
        Test Case 'X.testAway' skipped (0.001 seconds)
        /p/Tests/K.swift:15: X.testNone : Test skipped
        Test Case 'X.testNone' skipped (0.1 seconds)
        /p/Tests/K.swift:16: X.testIf : Test skipped: required true value but got false - not here
        Test Case 'X.testIf' skipped (0.0 seconds)
        /p/Tests/K.swift:17: -[K.X testMac] : Test skipped - no "server" - here
        Test Case '-[K.X testMac]' skipped (0.001 seconds).
        """)
      == ", 4 of them skipped: X.testAway, -[K.X testMac] (the reason given: no \"server\" - here); "
      + "X.testNone (no reason was given); "
      + "X.testIf (the reason given: required true value but got false - not here)")
}
