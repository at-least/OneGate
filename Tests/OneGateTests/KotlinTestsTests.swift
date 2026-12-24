import Testing

@testable import OneGate
@testable import OneGateSteps

@Test func aFailureInTheLastOfManyReportsIsSaidBeforeTheClassesCounts() {
  let passed = (1...30).map { #"<testsuite name="app.T\#($0)" tests="1" failures="0">"# }
  let failed =
    "<testsuite name=\"app.Last\" tests=\"1\" failures=\"1\">\n<failure message=\"wanted 1, got 2\">"
  let lines = kotlinWhy(reports: passed + [failed]).split(separator: "\n")
  #expect(lines.first == "<failure message=\"wanted 1, got 2\">")
  #expect(lines.count == 21)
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
  #expect(counted?.notPassed == 3)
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

@Test func theFirstTwentyFailuresAreSaidThenTheClassesCounts() {
  let reports = (1...25).map { "<failure message=\"wanted \($0), got \($0 + 1)\">" }
  let lines = kotlinWhy(reports: reports).split(separator: "\n")
  #expect(lines.count == 20)
  #expect(lines.first == "<failure message=\"wanted 1, got 2\">")
  #expect(lines.last == "<failure message=\"wanted 20, got 21\">")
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
