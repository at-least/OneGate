import Foundation
import OneGate
import OneGateFixtures
import Testing

private struct Ended {
  let end: End
  let text: String
  let passed: RecordedPass?
}

/// A gate whose step `held/waits` is under way when the signal comes, its lines and its errors in one file.
private func ended(by word: String) throws -> Ended {
  try inRepository(["a": "a"]) { folder in
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), "ended-by", word], in: folder)
    return Ended(
      end: end, text: text, passed: try recordedPass(of: ["held"], repository: folder))
  }
}

@Test(arguments: [("INT", SIGINT), ("TERM", SIGTERM), ("HUP", SIGHUP)])
func aGateEndedByASignalSaysWhichWhoSentItWhereItWasAndWhatItDid(name: String, signal: Int32)
  throws
{
  let ran = try ended(by: name)
  #expect(ran.end == .exited(128 + signal))
  let lines = ran.text.split(separator: "\n").map(String.init)
  let came = try #require(lines.first { $0.hasPrefix("gate: SIG\(name), sent by ") }, "\(ran.text)")
  let sent = try #require(
    came.firstMatch(
      of: #/sent by process (\d+) \((.*)\), \d+ s into the step held/waits:/#), "\(came)")
  let script = "sh -c kill -\(name) $PPID; while :; do :; done"
  #expect(sent.output.2 == script)
  let last = try #require(lines.last)
  #expect(
    last.hasPrefix("gate: ended by SIG\(name), exit status \(128 + signal), "), "\(last)")
  #expect(
    last.contains(" s into the step held/waits. Ended: \(script) (process \(sent.output.1))."),
    "\(last)")
  let folder = try #require(lines.first { $0.hasPrefix("folder ") }).dropFirst("folder ".count)
  #expect(last.contains("Deleted: the folder \(folder)."), "\(last)")
  #expect(last.contains("Left: nothing it knows of."), "\(last)")
  #expect(last.hasSuffix("Recorded as passed: no step and no part."), "\(last)")
  #expect(!FileManager.default.fileExists(atPath: String(folder)))
  #expect(ran.passed == nil)
}

@Test func aGateThatEndsItselfSaysThatItSentTheSignal() throws {
  let ran = try ended(by: "itself")
  #expect(ran.end == .exited(128 + SIGTERM))
  #expect(
    ran.text.contains("gate: SIGTERM, which this gate sent itself, 0 s into the step held/waits: "),
    "\(ran.text)")
  #expect(ran.text.contains(" Ended: no program, as none ran. "), "\(ran.text)")
}

/// The gate outside a container reads the place of the one inside from the file, which a step's own gate would write over.
@Test func aGateInAContainerAloneSaysItsPlaceInTheFileGivenForIt() throws {
  try inRepository(["a": "a"]) { folder in
    let place = "\(folder)/../place"
    let (end, text) = try attempt(
      [
        "env", "ONEGATE_PLACE=\(place)", try besideTheTests("interrupted-gate"), "ended-by", "told",
      ],
      in: folder)
    #expect(end == .exited(128 + SIGTERM))
    #expect(text.contains("a program is given no place\n"), "\(text)")
    #expect(try String(contentsOfFile: place, encoding: .utf8) == "in the step held/waits")
  }
}

@Test func aSecondSignalIsSaidWithWhatItLeavesUndone() throws {
  let ran = try ended(by: "twice")
  #expect(ran.end == .signaled(SIGTERM))
  #expect(ran.text.contains("gate: SIGINT, sent by process "), "\(ran.text)")
  #expect(ran.text.contains(#/\ngate: SIGTERM after another signal, sent by process \d+ \(.*\),/#))
  #expect(ran.text.hasSuffix("its cleanup undone: what its steps made may be left"), "\(ran.text)")
}
