import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func aSecondGateWaitsForTheFirstToReleaseTheLock() throws {
  let name = "test-\(UUID().uuidString)"
  let lock = "\(NSHomeDirectory())/.cache/onegate/locks/\(name).lock"
  defer { try? FileManager.default.removeItem(atPath: lock) }
  try inFolder { folder in
    let ready = "\(folder)/ready"
    let holder = try Running([try besideTheTests("interrupted-gate"), "holds-lock", name, ready])
    while !FileManager.default.fileExists(atPath: ready) { usleep(10_000) }
    var said: [Line] = []
    try holdTheGateLock(named: name) { said.append($0) }
    #expect(
      said == [.passed("gate: waiting for the other run of the gate \(name) to end (\(lock))")])
    #expect(try holder.wait() == .exited(0))
  }
}

/// So an agent's onegate test never waits for the background's run of every step.
@Test func aRunThatGivesWayEndsOnceAnotherWaits() throws {
  let name = "test-\(UUID().uuidString)"
  let lock = "\(NSHomeDirectory())/.cache/onegate/locks/\(name)"
  defer {
    for end in ["lock", "waiting"] { try? FileManager.default.removeItem(atPath: "\(lock).\(end)") }
  }
  try inRepository(["a": "1"]) { folder in
    let ready = "\(folder)/../ready"
    let output = "\(folder)/../output"
    let background = try Running(
      [try besideTheTests("interrupted-gate"), "gives-way", name, ready], in: folder, output: output
    )
    while !FileManager.default.fileExists(atPath: ready) { usleep(10_000) }
    let began = ContinuousClock.now
    try holdTheGateLock(named: name) { _ in }
    // its program, which would sleep for a minute, is ended with it
    #expect(ContinuousClock.now - began < .seconds(30))
    #expect(try background.wait() == .exited(143))
    let said = try String(contentsOfFile: output, encoding: .utf8)
    #expect(said.contains("another run waits for the gate \(name), so this one gives way and ends"))
  }
}

@Test func aLockNameThatHoldsASlashIsRefused() {
  #expect(throws: Refused.self) { try holdTheGateLock(named: "a/b") { _ in } }
}
