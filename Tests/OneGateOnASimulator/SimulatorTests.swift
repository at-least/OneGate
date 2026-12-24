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

  /// Both on one run, as each boots a simulator: on for the work, gone after it passed, and after it failed.
  @Test func aSimulatorIsOnForItsWorkAndGoneHoweverThatEnded() throws {
    let said = Mutex<[Line]>([])
    func note(_ line: Line) { said.withLock { $0.append(line) } }
    let udid = try withSimulator("iPhone 17 Pro", iOS: .newest, say: note) { simulator in
      let now = try state(of: simulator.udid)
      #expect(now.contains("(Booted)"))
      // the lock every gate and command of this Mac takes turns by
      let turn = unsafe open(
        "\(NSHomeDirectory())/\(locksFolderInHome)/one simulator.lock", O_RDWR | O_CLOEXEC)
      defer { close(turn) }
      #expect(turn >= 0)
      #expect(flock(turn, LOCK_EX | LOCK_NB) != 0)
      return simulator.udid
    }
    #expect(try state(of: udid) == "none")
    #expect(said.withLock { $0.count } >= 2)

    let failed = Mutex("")
    #expect(throws: Failed.self) {
      try withSimulator("iPhone 17 Pro", iOS: .newest) { simulator in
        failed.withLock { $0 = simulator.udid }
        throw Failed()
      }
    }
    let left = failed.withLock { $0 }
    #expect(!left.isEmpty)
    #expect(try state(of: left) == "none")
  }
#endif
