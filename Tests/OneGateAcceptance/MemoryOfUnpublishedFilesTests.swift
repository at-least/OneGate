import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The most memory held, in bytes, by a `one-gate test` in a repository with one text of `blocks` of a megabyte, which
/// holds a key at its end: not committed, or in a commit that is not pushed.
private func memoryHeld(ofATextOf blocks: Int, isCommitted: Bool, isOnOneLine: Bool) throws -> Int {
  let gate = describedGate(describedStep("unit", "true"))
  return try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    // by the disk, as a text made here whole would be this process's memory
    let end = isOnOneLine ? ";" : "\n"
    let block = Data(
      String(repeating: String(repeating: "one two ", count: 127) + "a, b, c\(end)", count: 1024)
        .utf8)
    let path = "\(folder)/data.txt"
    try Data().write(to: URL(fileURLWithPath: path))
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
    for _ in 0..<blocks { try file.write(contentsOf: block) }
    try file.write(contentsOf: Data(" \(madeUpToken)\n".utf8))
    try file.close()
    if isCommitted { try commit("Data\n\nGate: none\nUntested: none", in: folder) }
    let ran = try attempt(
      ["env"] + onThisMachine() + [
        try besideTheTests("interrupted-gate"), "memory-of-one-gate", "test",
      ], in: folder)
    let text = ran.text.asOneLog
    try #require(ran.end == .exited(1), "\(text)")
    let line = isOnOneLine ? 1 : blocks * 1024 + 1
    let place = isCommitted ? ", data.txt:\(line): " : "data.txt:\(line), not committed: "
    try #require(text.contains("\(place)a GitHub token\n"), "\(text)")
    let held = try #require(text.components(separatedBy: "held at most ").last)
    return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(text)")
  }
}

/// Nothing bounds a file that is not pushed yet: of two texts, the one of 40 MB more is to cost less than a quarter of
/// that in each `one-gate test`.
@Test(arguments: [(false, false), (true, false), (true, true)])
func theMemoryOfAGateDoesNotFollowATextThatIsNotPushed(isCommitted: Bool, isOnOneLine: Bool) throws
{
  let short = try memoryHeld(ofATextOf: 1, isCommitted: isCommitted, isOnOneLine: isOnOneLine)
  let long = try memoryHeld(ofATextOf: 41, isCommitted: isCommitted, isOnOneLine: isOnOneLine)
  #expect(long - short < 10_000_000, "\(short) bytes, then \(long)")
}
