import Foundation
import OneGate
import OneGateFixtures
import Testing

private func gate(in place: String) throws -> (end: End, output: String, errors: String) {
  try inRepository(["a": "a"]) { folder in
    let (output, errors) = ("\(folder)/../output", "\(folder)/../errors")
    let end = try Running(
      [try besideTheTests("interrupted-gate"), place], in: folder, output: .file(output),
      errors: .file(errors)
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
  #expect(withoutTheMachine(errors).contains("said: fails failed after 0s: planted\n"))
  #expect(errors.contains("gate: failed at said/fails\n"))
  #expect(!errors.contains("passes passed"))
}

@Test func aLineSaidIsWrittenThoughTheGateIsKilledAfterIt() throws {
  let (end, output, _) = try gate(in: "says-then-killed")
  #expect(end == .signaled(SIGKILL))
  #expect(output == "said before the kill\n")
}
