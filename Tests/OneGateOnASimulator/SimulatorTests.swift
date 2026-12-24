#if os(macOS)
  import Foundation
  import OneGate
  import Synchronization
  import Testing

  private func state(of udid: String) throws -> String {
    try answer(["xcrun", "simctl", "list", "devices"]).split(separator: "\n")
      .first { $0.contains(udid) }.map(String.init) ?? "none"
  }

  private struct Failed: Error {}

  /// On for the work, gone after it passed, and after it failed: both in one turn of the Mac's, as another project's gate
  /// may hold that for an hour, and this would wait for it twice. What the turn itself holds, `withSimulator` alone, is
  /// tested with a stand-in's simulators in OneGateAcceptance. Each line is printed as it is said, a wait's too.
  @Test func aSimulatorIsOnForItsWorkAndGoneHoweverThatEnded() throws {
    let said = Mutex(0)
    func note(_ line: Line) {
      say(line)
      said.withLock { $0 += 1 }
    }
    try inOneTurnForSimulators("iPhone 17 Pro", iOS: .newest, say: note) { turn in
      let udid = try turn.withOne { simulator in
        let now = try state(of: simulator.udid)
        #expect(now.contains("(Booted)"))
        // the lock every gate and command of this Mac takes turns by
        let lock = unsafe open(
          "\(NSHomeDirectory())/\(locksFolderInHome)/one simulator.lock", O_RDWR | O_CLOEXEC)
        defer { close(lock) }
        #expect(lock >= 0)
        #expect(flock(lock, LOCK_EX | LOCK_NB) != 0)
        return simulator.udid
      }
      #expect(try state(of: udid) == "none")
      #expect(said.withLock { $0 } >= 2)

      let failed = Mutex("")
      #expect(throws: Failed.self) {
        try turn.withOne { simulator in
          failed.withLock { $0 = simulator.udid }
          throw Failed()
        }
      }
      let left = failed.withLock { $0 }
      #expect(!left.isEmpty)
      #expect(try state(of: left) == "none")
    }
  }
#endif
