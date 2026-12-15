import Foundation
import OneGate
import Testing

@Test func aPassingProgramAnswersItsOutputAndItsErrors() throws {
  #expect(try passing(["sh", "-c", "echo out; echo err >&2"], fix: "unused") == "out\nerr")
}

@Test func aProgramThatFailsIsRefusedWithTheLinesThatSayWhyAndTheFix() {
  #expect {
    try passing(["sh", "-c", "echo a; echo 'error: b' >&2; echo c; exit 3"], fix: "mend b")
  } throws: {
    "\($0)".hasSuffix(
      "error: b\nsh -c echo a; echo 'error: b' >&2; echo c; exit 3 ended with exit status 3: mend b"
    )
  }
}

@Test func aProgramThatPrintedNothingIsRefusedWithItsEndAndTheFix() {
  #expect {
    try passing(["false"], fix: "mend it")
  } throws: {
    "\($0)" == "false ended with exit status 1: mend it"
  }
}

@Test func anOutputNotReadAsPassedIsRefusedThoughTheProgramEndedWithZero() throws {
  #expect {
    try passing(["echo", "Test run with 0 tests passed"], fix: "write a test") {
      !$0.contains("with 0 tests")
    }
  } throws: {
    "\($0)" == "Test run with 0 tests passed\nwrite a test"
  }
  #expect(
    try passing(["echo", "Test run with 2 tests passed"], fix: "write a test") {
      !$0.contains("with 0 tests")
    } == "Test run with 2 tests passed")
}

@Test func whyKeepsTheLinesOfSwiftsAndGosFailures() {
  let failures = [
    "✘ Test b() failed", "↳ expected 1", "a.swift:3:1: error: no b", "Test run with 2 tests failed",
    "--- FAIL: TestB (0.00s)", "FAIL\texample.com/b\t0.01s", "panic: b",
  ]
  #expect(
    why((["a"] + failures + ["c"]).joined(separator: "\n")) == failures.joined(separator: "\n"))
}

@Test func whyKeepsTheLastThirtyLinesWhenNoneIsMarked() {
  let lines = (1...40).map(String.init)
  #expect(why(lines.joined(separator: "\n")) == lines.suffix(30).joined(separator: "\n"))
}

@Test func whyKeepsTheFirstSixtyMarkedLines() {
  let lines = (1...70).map { "error: \($0)" }
  #expect(why(lines.joined(separator: "\n")) == lines.prefix(60).joined(separator: "\n"))
}

@Test func whyKeepsTheLinesOfTheMarksGiven() {
  #expect(why("a\nFAILED b\nerror: c", marks: ["FAILED"]) == "FAILED b")
}

@Test func aScriptsOwnMarkPicksItsLinesBesideTheCompilers() {
  #expect {
    try passing(
      ["sh", "-c", "echo 'a gone: x'; echo b; echo 'error: c'; exit 1"],
      marks: failureMarks + ["gone:"], fix: "mend c")
  } throws: {
    "\($0)".hasPrefix("a gone: x\nerror: c\nsh ")
  }
}
