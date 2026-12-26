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

private let bodyOfAKey = String(
  repeating: String(repeating: "Ab1", count: 21) + "C\n", count: 200)
private let madeUpPrivateKey =
  "-----BEGIN PRIVATE KEY-----\n\(bodyOfAKey)-----END PRIVATE KEY-----\n"

/// The bytes that are read of a log's end may begin within a private key, whose lines nothing tells for a key's then: what
/// stands in as many of them as the longest key has is left out, with the third key whole, which begins there and ends behind.
@Test func theRestOfAKeyThatTheReadBytesBeginInIsNotTold() throws {
  let keys = String(repeating: madeUpPrivateKey, count: 40)
  let end = try inALog("\(keys)gate: b\n", endOfOutput)
  let masked = String(repeating: "<a private key in PEM>\n", count: 17)
  #expect(end == "\(leftOut)\(masked)gate: b", "\(end.prefix(200))")
  // more of the first key among the bytes than is told in all
  let cut = try inALog("\(keys)gate: b\(String(repeating: "\n", count: 8000))", endOfOutput)
  #expect(!cut.contains("Ab1Ab1"), "\(cut.prefix(200))")
  #expect(cut.hasSuffix("<a private key in PEM>\ngate: b"), "\(cut.suffix(200))")
}

/// What a program that was killed printed of a key, with nothing but empty lines behind it.
@Test func aKeyThatNothingButEmptyLinesFollowIsToldNeitherAsTheEndNorAsTheFailuresKey() throws {
  let printed =
    "-----BEGIN PRIVATE KEY-----\n\(bodyOfAKey)\(String(repeating: "\n", count: 250_000))"
  try inALog(printed) { log in
    #expect(
      endOfOutput(log)
        == "(its last 262144 bytes are hardly more than keys and ends of lines, so none is told)")
    #expect(failureKey(of: nil, inEndOf: log) == "no step it names, its last line: none")
  }
}

/// No key goes on so far, and a program may print all it does on one line.
@Test(arguments: ["", "\n"])
func aLineLongerThanWhatIsReadIsToldByItsEnd(end: String) throws {
  let printed = String(repeating: "a b ", count: 100_000) + "the cause"
  let told = try inALog(printed + end, endOfOutput)
  #expect(told.hasPrefix(leftOut), "\(told.prefix(200))")
  #expect(told.hasSuffix("a b the cause"), "\(told.suffix(200))")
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

/// As a program of Windows' or one on a terminal ends its lines: a carriage return and a line feed are one character.
@Test func aLineThatEndsWithACarriageReturnTooIsToldWholeAndOnce() throws {
  let early = "server: unit failed after 3s: all it printed: /a/file"
  let end = "gate: failed at server/unit"
  let short = "\(early)\r\nits cause\r\n\(end)"
  let late = String(repeating: "b", count: charactersOfOutputTold)
  let (two, last) = (String(repeating: "c", count: 60), String(repeating: "d", count: 5900))
  for (printed, told) in [
    ("\(short)\r\n", short),
    ("\(early)\r\nits cause\r\n\(late)\r\n\(end)\r\n", "\(early)\n\(leftOut)\(end)"),
    // each line that is whole among the last characters, and not from the first bare line feed on
    ("\(late)\r\n\(two)\r\n\(last)\n\(end)\n", "\(leftOut)\(two)\r\n\(last)\n\(end)"),
  ] {
    let said = try inALog(printed, endOfOutputWithEachFailure)
    #expect(said == told, "\(said.prefix(200))")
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
