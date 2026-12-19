import OneGate
import OneGateFixtures
import Testing

@Test func eachLineThatStartsWithTestIsOneKotlinTest() {
  let file = """
    @Test fun a() {}
      @Test(timeout = 1) fun b() {}
        @Test
        fun c() {}
    // @Test fun commented()
    @Testable
    """
  #expect(kotlinTestsDeclared(in: file) == 3)
}

private func report(_ tests: Int, failures: Int = 0, skipped: Int = 0, errors: Int = 0) -> String {
  #"<?xml version="1.0"?>\#n<testsuite name="app.T\#(tests)" tests="\#(tests)" skipped="\#(skipped)" failures="\#(failures)" errors="\#(errors)" time="1">"#
}

@Test func aGradleRunPassesWhenItsReportsHoldEveryDeclaredTestAndNoFailure() throws {
  try refuseKotlinTestsOtherThan(
    24, end: .exited(0), output: "", reports: [report(11), report(13)])
}

@Test func aGradleRunIsRefusedForEachWayItsReportsFallShort() {
  let short: [(String, [String])] = [
    ("a count other than the declared", [report(11), report(12)]),
    ("a failure", [report(11), report(13, failures: 1)]),
    ("a skipped test", [report(11, skipped: 1), report(13)]),
    ("an error", [report(11), report(13, errors: 1)]),
    ("a report of no suite", [report(24), "<?xml version=\"1.0\"?>"]),
  ]
  for (what, reports) in short {
    #expect(throws: Refused.self, "\(what)") {
      try refuseKotlinTestsOtherThan(24, end: .exited(0), output: "", reports: reports)
    }
  }
  #expect(throws: Refused.self, "an end other than 0") {
    try refuseKotlinTestsOtherThan(
      24, end: .exited(1), output: "", reports: [report(11), report(13)])
  }
}

@Test func aRefusedGradleRunSaysWhatFailedAndEachClassesCount() {
  let failed =
    report(2, failures: 1) + "\n<failure message=\"expected:&lt;1&gt; but was:&lt;2&gt;\">"
  #expect {
    try refuseKotlinTestsOtherThan(
      3, end: .exited(1), output: "> Task :test\nT2 > b FAILED\nBUILD FAILED", reports: [failed])
  } throws: {
    afterTheFileNamed(in: "\($0)")
      == "> Task :test\nT2 > b FAILED\nBUILD FAILED\n<failure message=\"expected:&lt;1&gt; but was:&lt;2&gt;\">\n"
      + "<testsuite name=\"app.T2\" tests=\"2\" skipped=\"0\" failures=\"1\" errors=\"0\" time=\"1\">\n"
      + "Gradle ended with exit status 1; the test files declare 3 tests (a line that starts with @Test each), "
      + "and the JUnit reports hold 2, 1 of them failed, errored or skipped: mend each failure above; a declared "
      + "test in no class above is one Gradle did not compile or find"
  }
}

@Test func aGradleRunOfNoReportSaysTheTestsDidNotRun() {
  #expect {
    try refuseKotlinTestsOtherThan(1, end: .exited(1), output: "e: A.kt:1:1 no b", reports: [])
  } throws: {
    afterTheFileNamed(in: "\($0)")
      == "e: A.kt:1:1 no b\nGradle ended with exit status 1 and wrote no JUnit report: the tests did not build "
      + "or run; mend what the lines above say"
  }
}

@Test func testFilesThatDeclareNoTestAreRefusedThoughTheRunPassed() {
  #expect {
    try refuseKotlinTestsOtherThan(0, end: .exited(0), output: "", reports: [report(0)])
  } throws: {
    "\($0)"
      == "the test files declare no test (no line starts with @Test): write one, as a run of none passes"
  }
}

@Test func aGradleRunThatFailedAfterEveryTestPassedSaysSo() {
  #expect {
    try refuseKotlinTestsOtherThan(
      2, end: .exited(1), output: "BUILD FAILED", reports: [report(2)])
  } throws: {
    "\($0)".hasSuffix(
      "Gradle ended with exit status 1; the test files declare 2 tests (a line that starts with @Test each), and the "
        + "JUnit reports hold 2, 0 of them failed, errored or skipped: mend what the lines above say"
    )
  }
}

@Test func moreTestsRanThanTheFilesDeclareIsRefusedWithWhereTheyHide() {
  #expect {
    try refuseKotlinTestsOtherThan(1, end: .exited(0), output: "", reports: [report(2)])
  } throws: {
    "\($0)".hasSuffix(
      "the JUnit reports hold 2, 0 of them failed, errored or skipped: a test no line that starts with @Test "
        + "declares is counted by none: put its @Test at the start of a line")
  }
}

@Test func aReportOfNoSuiteIsRefusedAsNoGradleReport() {
  #expect {
    try refuseKotlinTestsOtherThan(1, end: .exited(0), output: "", reports: ["<html>"])
  } throws: {
    "\($0)".hasSuffix(
      "a report given holds no <testsuite> tag with its tests, failures, errors and skipped counts: only Gradle's "
        + "own XML reports may stand in build/test-results/<task>, so look at what else wrote one there"
    )
  }
}
