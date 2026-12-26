import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

/// A record as Swift Testing of Swift 6.4.3 writes it by version 6.3, but for its instant and its place's paths.
private func issue(
  _ test: String, at line: Int, _ messages: [String], isFailure: Bool = true
) throws -> String {
  let words = try messages.map { "{\"symbol\":\"details\",\"text\":\(try inJSON($0))}" }
    .joined(separator: ",")
  return """
    {"kind":"event","payload":{"issue":{"isFailure":\(isFailure),"isKnown":false,"severity":"error","sourceLocation":\
    {"column":4,"fileID":"KiteTests/Kites.swift","line":\(line)}},"kind":"issueRecorded","messages":[\(words)],\
    "testID":"KiteTests.Kites\\/\(test)\\/Kites.swift:3:4"},"version":"6.3.0"}
    """
}

private func inJSON(_ text: String) throws -> String {
  String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
}

private let begun =
  #"{"kind":"event","payload":{"kind":"runStarted","messages":[]},"version":"6.3.0"}"#
private let ended =
  #"{"kind":"event","payload":{"kind":"runEnded","messages":[]},"version":"6.3.0"}"#

/// What a refusal says of a run that printed `output` and whose event stream has these lines, nil where it has no file.
private func said(_ output: String, _ events: [String]?) throws -> String {
  try inFolder { folder in
    if let events { try write(["events": events.map { "\($0)\n" }.joined()], in: folder) }
    return saidOfFailuresNotPrinted(in: output, events: "\(folder)/events", step: "server/unit")
  }
}

private let lost = """
  ✘ Test flies() recorded an issue at Kites.swift:5:4: Expectation failed: a == 1
  ↳ a → 2
  ✘ Test flies() failed after 0.001 seconds with 1 issue.
  ✘ Test cases(system:status:) with 14 test cases failed after 2670.271 seconds with 1 issue.
  ✘ Test run with 2 tests in 1 suite failed after 2670.300 seconds with 2 issues.
  """

@Test func anIssueThatWasNotPrintedIsToldByTheEventStream() throws {
  let events = [
    begun, try issue("flies()", at: 5, ["Expectation failed: a == 1", "a → 2"]),
    try issue(
      "cases(system:status:)", at: 9, ["Caught error: the kite\nis no bird", "status → 3"]),
    ended,
  ]
  #expect(
    try said(lost, events) == """
      the tests below failed for what the run's event stream says, as swift test did not print all of these words:
      ✘ Test KiteTests.Kites/cases(system:status:) recorded an issue: Kites.swift:9:4: Caught error: the kite
      is no bird
      status → 3
      """)
}

/// Each was printed, though the words of the two are the same but for their place, and one stands under an argument.
@Test func anIssueThatWasPrintedIsNotToldAgain() throws {
  let events = [
    begun, try issue("a()", at: 5, ["Issue recorded", "the kite"]),
    try issue("b(n:)", at: 9, ["Issue recorded", "the kite"]),
    try issue("c()", at: 11, ["Issue recorded", "of no failure"], isFailure: false), ended,
  ]
  let first = "✘ Test a() recorded an issue at Kites.swift:5:4: Issue recorded\n↳ the kite\n"
  let second =
    "✘ Test b(n:) recorded an issue with 1 argument n → 2 at Kites.swift:9:4: Issue recorded\n↳ the kite\n"
  #expect(try said(first + second, events) == "")
  // of two with the same words the one whose place was not printed is told alone
  let told = try said(first, events)
  #expect(told.contains("KiteTests.Kites/b(n:) recorded an issue"), "\(told)")
  #expect(!told.contains("Kites/a()"), "\(told)")
}

@Test func aFailureThatNeitherHasTheWordsOfIsSaidWithTheCommandThatRunsItAlone() throws {
  let command = "one-gate test --step 'server/unit' --filter 'cases(system:status:)'"
  let none = try said(lost, nil)
  #expect(
    none
      == "the test cases(system:status:) failed with 1 issue, and swift test printed the words of 0: why it failed is not "
      + "known, as the run's event stream is not there, as of a run that was ended before swift test wrote it: run it "
      + "alone, by \(command)")
  // killed within a record
  let cut = try said(
    lost, [begun, String(try issue("cases(system:status:)", at: 9, ["a"]).prefix(90))])
  #expect(
    cut.contains("event stream ends before the run did: run it alone, by \(command)"), "\(cut)")
  // one that holds the words of the test says no more of it, though it ends early
  let held = try said(lost, [begun, try issue("cases(system:status:)", at: 9, ["the kite"])])
  #expect(held.hasSuffix("recorded an issue: Kites.swift:9:4: the kite"), "\(held)")
}

/// A warning and a known issue fail no test, and a display name is none that a filter finds.
@Test func theIssuesCountedAreThoseThatFailATest() {
  let tests = testsWithIssuesNotPrinted(
    """
    ✘ Test a() recorded an issue at A.swift:1:1: Issue recorded
    ✘ Test a() failed after 0.1 seconds with 3 issues (including 1 warning and 1 known issue).
    ✘ Test "the kite (small)" failed after 0.1 seconds with 2 issues (including 1 warning).
    ✘ Suite Kites failed after 0.1 seconds with 5 issues.
    ✔ Test b() passed after 0.1 seconds with 1 known issue.
    """)
  #expect(tests.map(\.name) == ["\"the kite (small)\""])
  #expect(tests.map(\.issues) == [1])
}

/// The stream is far longer than what is held of it, in its issues, in their words and in one record.
@Test func whatIsHeldOfAnEventStreamIsBounded() throws {
  func read(_ events: [String]) throws -> IssuesOfTheEventStream {
    try inFolder { folder in
      try write(["events": events.map { "\($0)\n" }.joined()], in: folder)
      return IssuesOfTheEventStream(file: "\(folder)/events")
    }
  }
  let small = try issue("a()", at: 5, ["a"])
  let many = try read([begun] + Array(repeating: small, count: 5000) + [ended])
  #expect(many.recorded.count == IssuesOfTheEventStream.mostIssues)
  #expect(many.amiss?.hasPrefix("has 4000 records more than are read") == true, "\(many)")
  let large = try issue("a()", at: 5, [String(repeating: "a", count: 500_000)])
  let long = try read([begun] + Array(repeating: large, count: 20) + [ended])
  #expect(
    long.recorded.reduce(0) { $0 + $1.text.utf8.count }
      <= IssuesOfTheEventStream.mostBytesOfTheirWords)
  #expect(long.recorded.count == 8)
  let longer = try issue("a()", at: 5, [String(repeating: "a", count: 5_000_000)])
  let one = try read([begun, longer, small, ended])
  #expect(one.recorded.count == 1)
  #expect(one.amiss?.hasPrefix("has 1 records more") == true, "\(one)")
}
