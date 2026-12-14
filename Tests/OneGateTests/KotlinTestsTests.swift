import Testing

@testable import OneGate

@Test func aFailureInTheLastOfManyReportsIsSaidBeforeTheClassesCounts() {
  let passed = (1...30).map { #"<testsuite name="app.T\#($0)" tests="1" failures="0">"# }
  let failed =
    "<testsuite name=\"app.Last\" tests=\"1\" failures=\"1\">\n<failure message=\"wanted 1, got 2\">"
  let lines = kotlinWhy(reports: passed + [failed]).split(separator: "\n")
  #expect(lines.first == "<failure message=\"wanted 1, got 2\">")
  #expect(lines.count == 21)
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
