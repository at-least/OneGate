import Foundation
import OneGate
import OneGateFixtures
import Testing

private func gate(in place: String) throws -> (end: End, output: String, errors: String) {
  try inRepository(["a": "a"]) { folder in
    let (output, errors) = ("\(folder)/../output", "\(folder)/../errors")
    let end = try Running(
      [try besideTheTests("interrupted-gate"), place], in: folder, output: output, errors: errors
    ).wait()
    return (
      end, try String(contentsOfFile: output, encoding: .utf8),
      try String(contentsOfFile: errors, encoding: .utf8)
    )
  }
}

@Test func aGateSaysPassedLinesToItsOutputAndFailedOnesToItsErrors() throws {
  let (end, output, errors) = try gate(in: "says")
  #expect(end == .exited(1))
  #expect(output.contains("said: passes passed"))
  #expect(!output.contains("failed"))
  #expect(errors.contains("said: fails failed after 0s: planted\n"))
  #expect(errors.contains("gate: failed at said/fails\n"))
  #expect(!errors.contains("passes passed"))
}

@Test func aLineSaidIsWrittenThoughTheGateIsKilledAfterIt() throws {
  let (end, output, _) = try gate(in: "says-then-killed")
  #expect(end == .signaled(SIGKILL))
  #expect(output == "said before the kill\n")
}

@Test func exitOnErrorAnswersWhatItsWorkMade() throws {
  let (end, output, errors) = try gate(in: "answers")
  #expect(end == .exited(0))
  #expect(output == "answered 7\n")
  #expect(errors.isEmpty)
}

@Test func exitOnErrorSaysTheErrorAndEndsWithOne() throws {
  let (end, output, errors) = try gate(in: "throws")
  #expect(end == .exited(1))
  #expect(errors == "gate: planted\n")
  #expect(!output.contains("after ran"))
}

@Test func exitOnErrorAfterASignalEndsWithTheSignalsEndAndSaysTheSignalAndNoOtherError() throws {
  let (end, output, errors) = try gate(in: "throws-signalled")
  #expect(end == .exited(128 + SIGINT))
  let lines = errors.split(separator: "\n")
  #expect(lines.count == 2, "\(errors)")
  #expect(errors.hasPrefix("gate: SIGINT, which this gate sent itself, "), "\(errors)")
  #expect(errors.contains("\ngate: ended by SIGINT, exit status 130, "), "\(errors)")
  #expect(!output.contains("after ran"))
}
