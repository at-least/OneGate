import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What `read` makes of the file of a log that holds `printed`.
func inALog<Made>(_ printed: String, _ read: (_ log: String) throws -> Made) throws -> Made {
  try inFolder { folder in
    try write(["log": printed], in: folder)
    return try read("\(folder)/log")
  }
}

private let leftOut = "(what it printed before this is left out)\n"
/// Longer than what is read of a log's end.
private let long = String(repeating: String(repeating: "a", count: 99) + "\n", count: 5000)

@Test func theEndOfALongOutputIsToldInWholeLinesAndSaysWhatItLeavesOut() throws {
  let last = String(repeating: "b", count: charactersOfOutputTold - 10)
  for (printed, told) in [
    ("gate: a\nb\n", "gate: a\nb"), ("\n", "nothing"), ("", "nothing"),
    ("gate: the first line\n\(last)\n", "\(leftOut)\(last)"),
    // of a log that is not read whole
    ("\(long)\(last)\n", "\(leftOut)\(last)"),
    // its last bytes begin within a line that is longer than they are
    ("\(long.replacing("\n", with: " "))\ngate: b\n", "\(leftOut)gate: b"),
  ] {
    let end = try inALog(printed, endOfOutput)
    #expect(end == told, "\(end.prefix(200))")
  }
}

/// The last line is what tells two failures of no step apart.
@Test func theLastLineOfALongLogIsItsFailuresKey() throws {
  let key = try inALog("\(long)gate: no docker\n\n") { failureKey(of: nil, inEndOf: $0) }
  #expect(key == "no step it names, its last line: gate: no docker")
}

/// The bytes that are read of a log's end may begin within a private key, whose lines nothing tells for a key's then: where
/// they are masked to so little that its rest would be told with them, none is.
@Test func theRestOfAKeyThatTheReadBytesBeginInIsNotTold() throws {
  let body = String(repeating: String(repeating: "Ab1", count: 21) + "C\n", count: 200)
  let key = "-----BEGIN PRIVATE KEY-----\n\(body)-----END PRIVATE KEY-----\n"
  let end = try inALog(String(repeating: key, count: 40) + "gate: b\n", endOfOutput)
  #expect(!end.contains("Ab1Ab1"), "\(end.prefix(200))")
  #expect(end.contains("hardly more than keys"), "\(end.prefix(200))")
}

/// A step that failed early is told though what a later one printed fills the end.
@Test(arguments: ["", ", after a wait of 60s for the lock of the gate kite"])
func theFirstLineOfEachFailureIsToldBeforeTheEndOfALongOutput(waited: String) throws {
  let early = "server: unit failed after 3s\(waited): all it printed: /a/file"
  let late = String(repeating: "b", count: charactersOfOutputTold)
  let end = "gate: failed at server/unit"
  for (printed, told) in [
    ("\(early)\nits cause\n\(late)\n\(end)\n", "\(early)\n\(leftOut)\(end)"),
    ("\(early)\n\(end)\n", "\(early)\n\(end)"),
  ] {
    #expect(try inALog(printed, endOfOutputWithEachFailure) == told)
  }
}

/// The first line of a failure goes into a message as the end does, and a key in it is told by its kind too.
@Test func aKeyInTheFirstLineOfAFailureIsToldByItsKind() throws {
  let late = String(repeating: "b", count: charactersOfOutputTold)
  let printed =
    "server: unit failed after 3s: KEY=\(madeUpToken)\n\(late)\ngate: failed at server/unit\n"
  #expect(
    try inALog(printed, endOfOutputWithEachFailure)
      == "server: unit failed after 3s: KEY=<a GitHub token>\n\(leftOut)gate: failed at server/unit"
  )
}

/// A gate may have hundreds of steps, each of whose first lines may be as long as a compiler's words.
@Test func theFirstLinesOfTooManyFailuresAreCountedAndTheirSearchIsTold() throws {
  let failures = (1...100).map {
    "p: s\($0) failed after 3s: \(String(repeating: "c", count: 180))"
  }
  let longest = "p: long failed after 3s: \(String(repeating: "d", count: 200_000))"
  let printed = "\(longest)\n\(failures.joined(separator: "\n"))\n\(long)gate: failed\n"
  try inALog(printed) { log in
    let told = endOfOutputWithEachFailure(log).split(separator: "\n").map(String.init)
    #expect(told[0] == "\(longest.prefix(1000)) …")
    let whole = told.dropFirst().prefix { $0.hasPrefix("p: ") }
    #expect(Array(whole) == Array(failures.prefix(whole.count)))
    #expect(whole.count > 20)
    #expect(
      told[1 + whole.count]
        == "(the first lines of \(100 - whole.count) more failures are left out, as 6000 characters of them are told at the most: "
        + "grep ' failed after ' '\(log)' prints them all)")
    #expect(told[2 + whole.count] + "\n" == leftOut)
  }
}
