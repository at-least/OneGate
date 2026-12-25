import Testing

@testable import OneGate
@testable import OneGateSteps

@Test func aFailureInTheLastOfManyReportsIsSaidBeforeTheClassesCounts() {
  let passed = (1...30).map { #"<testsuite name="app.T\#($0)" tests="1" failures="0">"# }
  let failed =
    "<testsuite name=\"app.Last\" tests=\"1\" failures=\"1\">\n<failure message=\"wanted 1, got 2\">"
  let lines = kotlinWhy(reports: passed + [failed]).split(separator: "\n")
  #expect(lines.first == "<failure message=\"wanted 1, got 2\">")
  #expect(lines.count == 22)
  #expect(lines.last == "and 11 more classes, which the reports in the file named above hold")
}

@Test func aRunThatNamesAFileAndALineOfItsOwnIsRefused() {
  #expect {
    try ktfmtChanged((.exited(1), "src/A.kt\nsome other note"), files: ["src/A.kt"])
  } throws: {
    "\($0)"
      == "src/A.kt\nsome other note\nktfmt ended with exit status 1: mend what it says above"
  }
}

@Test func theTestsAndThoseNotPassedAreCountedOverEveryReport() {
  let counted = kotlinTestsRan(reports: [
    "<testsuite name=\"app.A\" tests=\"3\" failures=\"1\" errors=\"0\" skipped=\"0\">",
    "<testsuite name=\"app.B\" tests=\"2\" failures=\"0\" errors=\"1\" skipped=\"1\">",
  ])
  #expect(counted?.tests == 5)
  #expect(counted?.failed == 2)
  #expect(counted?.skipped == 1)
}

@Test func aReportWithNoTestsuiteTagOrWithoutEveryCountHoldsNoCount() {
  #expect(kotlinTestsRan(reports: ["What went wrong: build failed"]) == nil)
  #expect(kotlinTestsRan(reports: ["<testsuite name=\"app.A\" tests=\"3\" failures=\"0\">"]) == nil)
  #expect(
    kotlinTestsRan(reports: [
      "<testsuite name=\"app.A\" tests=\"3\" failures=\"0\" errors=\"0\" skipped=\"0\">",
      "no tag in this one",
    ]) == nil)
}

@Test func theFirstTwentyFailuresAreSaidThenTheClassesCounts() throws {
  let reports = (1...25).map { "<failure message=\"wanted \($0), got \($0 + 1)\">" }
  let lines = kotlinWhy(reports: reports).split(separator: "\n")
  try #require(lines.count == 21, "\(lines)")
  #expect(lines.first == "<failure message=\"wanted 1, got 2\">")
  #expect(lines[19] == "<failure message=\"wanted 20, got 21\">")
  #expect(lines.last == "and 5 more failures, which the reports in the file named above hold")
}

@Test func aKotlinFailuresLineThatIsCutEndsInAnEllipsis() {
  let long = kotlinWhy(reports: ["<failure message=\"\(String(repeating: "x", count: 300))\">"])
  #expect(long == "<failure message=\"\(String(repeating: "x", count: 240 - 18)) …")
  #expect(kotlinWhy(reports: ["<failure message=\"x\">"]) == "<failure message=\"x\">")
}

@Test func aSkippedKotlinTestIsNamedWithTheReasonJUnitWrote() {
  let report = """
    <testsuite name="app.A" tests="4" failures="0" errors="0" skipped="2">
      <testcase name="passes()" classname="app.A" time="0.1"/>
      <testcase name="waits()" classname="app.A" time="0.0">
        <skipped/>
      </testcase>
      <testcase name="needs a disk" classname="app.A" time="0.0">
        <skipped message="no disk"/>
      </testcase>
      <testcase name="last()" classname="app.A" time="0.0"/>
      <system-out><![CDATA[<skipped]]></system-out>
    </testsuite>
    """
  #expect(
    kotlinTestsSkipped(reports: [report]) == [
      SkippedTest(name: "app.A.waits()", reason: nil),
      SkippedTest(name: "app.A.needs a disk", reason: "no disk"),
    ])
}

@Test func ktfmtsEndOfOneIsAChangeOnlyWhenEachLineNamesAFileGiven() throws {
  let files = ["src/A.kt", "src/B C.kt"]
  #expect(try ktfmtChanged((.exited(0), ""), files: files) == nil)
  #expect(try ktfmtChanged((.exited(1), "src/B C.kt"), files: files) == "src/B C.kt")
  #expect(
    try ktfmtChanged(
      (.exited(1), "Done formatting src/A.kt\nDone formatting src/B C.kt"), files: files)
      == "Done formatting src/A.kt\nDone formatting src/B C.kt")
  // as ktfmt 0.65.1 printed them, on Kotlin it cannot read and on a JDK too old for it
  for output in [
    "src/A.kt:1:7: error: Expecting ')'",
    "Error: LinkageError occurred while loading main class com.facebook.ktfmt.cli.Main",
  ] {
    #expect {
      try ktfmtChanged((.exited(1), output), files: files)
    } throws: {
      "\($0)" == "\(output)\nktfmt ended with exit status 1: mend what it says above"
    }
  }
  #expect(throws: Refused.self) { try ktfmtChanged((.signaled(9), ""), files: files) }
}

@Test func ktfmtsEndOfOneThatNamesNoFileIsRefused() {
  for output in ["", "\n"] {
    #expect {
      try ktfmtChanged((.exited(1), output), files: ["src/A.kt"])
    } throws: {
      "\($0)".hasSuffix("ktfmt ended with exit status 1: mend what it says above")
    }
  }
}

/// A test is counted in a file of CRLF lines, and on a line indented by tabs.
@Test func aTestIsCountedWhateverTheLinesEndAndTheirIndent() {
  let file =
    "class A {\r\n  @Test\r\n  fun a() {}\r\n\t@Test fun b() {}\n\t \t@Test(timeout = 1) fun c() {}\n}\n"
  #expect(kotlinTestsDeclared(in: file) == 3)
}
