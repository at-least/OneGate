import Foundation
import OneGate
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

@Test func aLockNameThatHoldsASlashIsRefused() {
  #expect(throws: Refused.self) { try holdTheGateLock(named: "a/b") { _ in } }
}
