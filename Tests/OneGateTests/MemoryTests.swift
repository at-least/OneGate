import Foundation
import Testing

@testable import OneGate

#if os(Linux)
  /// Out of memory, what the gate started dies before the session that started the gate.
  @Test func aProgramAndWhatItStartsDieFirstOutOfMemory() throws {
    let (end, text) = try attempt([
      "sh", "-c", "cat /proc/self/oom_score_adj; sh -c 'cat /proc/self/oom_score_adj'",
    ])
    #expect(end == .exited(0))
    #expect(text == "900\n900")
    let own = try String(contentsOfFile: "/proc/self/oom_score_adj", encoding: .utf8)
    #expect(own != "900\n")
  }
#endif

@Test func aKillForMemoryIsSaidWithTheFailure() {
  #expect(memoryKills(in: "low 0\noom 3\noom_kill 2\noom_group_kill 0\n") == 2)
  #expect(memoryKillsSaid(before: 2, after: 2) == "")
  #expect(memoryKillsSaid(before: nil, after: nil) == "")
  #expect(
    memoryKillsSaid(before: 2, after: 5).hasPrefix(
      "\nthe kernel killed 3 processes for memory meanwhile"))
}
