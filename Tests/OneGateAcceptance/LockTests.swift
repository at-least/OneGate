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
    let waited = "\(folder)/waited"
    let holder = try Running(
      [
        try besideTheTests("interrupted-gate"), "holds-lock", name, ready, waited,
      ], output: .ofThisProcess, errors: .ofThisProcess)
    while !FileManager.default.fileExists(atPath: ready) { usleep(10_000) }
    var said: [Line] = []
    try holdTheGateLock(named: name) {
      said.append($0)
      _ = FileManager.default.createFile(atPath: waited, contents: nil)
    }
    #expect(
      said == [.passed("gate: waiting for the other run of the gate \(name) to end (\(lock))")])
    #expect(try holder.wait() == .exited(0))
  }
}

/// So an agent's one-gate test never waits for the background's run of every step.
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
      [try besideTheTests("interrupted-gate"), "gives-way", name, ready], in: folder,
      output: .file(output), errors: .ofThisProcess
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

@Test func aSignalEndsTheWaitForAGatesLockWhateverThreadIsGivenIt() throws {
  let name = "test-\(UUID().uuidString)"
  let lock = "\(NSHomeDirectory())/\(locksFolderInHome)/\(name)"
  defer {
    for end in ["lock", "waiting"] { try? FileManager.default.removeItem(atPath: "\(lock).\(end)") }
  }
  try inFolder { folder in
    try write(["\(name).lock": ""], in: (lock as NSString).deletingLastPathComponent)
    let held = unsafe open("\(lock).lock", O_RDWR | O_CLOEXEC)
    defer { close(held) }
    #expect(flock(held, LOCK_EX | LOCK_NB) == 0)
    let script = """
      "$1" waits-for-lock "$2" >"$3" 2>&1 &
      pid=$!
      until grep -qs "waiting for the other run of the gate" "$3"; do sleep 0.05; done
      sleep 0.5
      kill -TERM $pid
      wait $pid
      """
    let said = "\(folder)/said"
    let (end, _) = try attempt(
      ["bash", "-c", script, "bash", try besideTheTests("interrupted-gate"), name, said],
      stoppingAfter: 20)
    #expect(
      end == .exited(128 + SIGTERM),
      "\((try? String(contentsOfFile: said, encoding: .utf8)) ?? "")")
  }
}

@Test func aLockNameThatHoldsASlashIsRefused() {
  #expect(throws: Refused.self) { try holdTheGateLock(named: "a/b") { _ in } }
}
