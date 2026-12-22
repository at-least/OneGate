import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// The other lets go once it has been said a second time that this one still waits.
@Test func whatWaitsForAFileSaysSoEachWhileAndThatItHasIt() throws {
  try inFolder { folder in
    let path = "\(folder)/file"
    let other = unsafe open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
    defer { close(other) }
    #expect(flock(other, LOCK_EX | LOCK_NB) == 0)
    var said: [String] = []
    let answer = try whileHolding(path, what: "the kite", sayingEach: .milliseconds(1)) { line in
      if case .passed(let text) = line { said.append(text) }
      if said.count == 3 { flock(other, LOCK_UN) }
    } _: {
      said.append("worked")
      return flock(other, LOCK_EX | LOCK_NB)
    }
    #expect(answer != 0, "the file was not held for the work")
    #expect(
      said.map { $0.replacing(/[0-9]+s/, with: "0s") } == [
        "onegate: waiting for the other process that holds the kite (\(path))",
        "onegate: still waiting, for 0s now, for the other process that holds the kite",
        "onegate: still waiting, for 0s now, for the other process that holds the kite",
        "onegate: waited 0s for the kite, and holds it now", "worked",
      ])
    // a program another test starts holds a copy of the descriptor closed above until it has begun, and the lock with it
    let limit = ContinuousClock.now + .seconds(30)
    var isLetGo = flock(other, LOCK_EX | LOCK_NB) == 0
    while !isLetGo, ContinuousClock.now < limit {
      usleep(10_000)
      isLetGo = flock(other, LOCK_EX | LOCK_NB) == 0
    }
    #expect(isLetGo, "the file is still held after the work")
  }
}
