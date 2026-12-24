import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The most memory held, in bytes, by what tells the end of a run whose log has `blocks` of a megabyte between the first
/// line of an early failure and its last lines.
private func memoryHeld(ofALogOf blocks: Int) throws -> Int {
  try inFolder { folder in
    let log = "\(folder)/log"
    let early = "p: early failed after 3s: all it printed: /a/file"
    try Data("\(early)\n".utf8).write(to: URL(fileURLWithPath: log))
    // by the disk, as a log made here whole would be this process's memory
    let block = Data(
      String(repeating: String(repeating: "a", count: 1023) + "\n", count: 1024).utf8)
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: log))
    try file.seekToEnd()
    for _ in 0..<blocks { try file.write(contentsOf: block) }
    try file.write(contentsOf: Data("the cause\ngate: the last line\n".utf8))
    try file.close()
    let ran = try attempt(
      [try besideTheTests("interrupted-gate"), "output-told", log], in: folder)
    let text = ran.text.asOneLog
    try #require(ran.end == .exited(0), "\(ran.end)")
    try #require(
      text.contains("\n\(early)\n(what it printed before this is left out)\n"), "\(text)")
    try #require(text.contains("\nthe cause\ngate: the last line\n"), "\(text)")
    try #require(text.contains("no step it names"), "\(text)")
    let held = try #require(text.components(separatedBy: "held at most ").last)
    return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(text)")
  }
}

/// A run prints for hours, and nothing bounds that: of two logs, the one of 100 MB more is to cost less than a tenth of
/// that.
@Test func theMemoryOfTellingARunsEndDoesNotFollowItsLog() throws {
  let short = try memoryHeld(ofALogOf: 1)
  let long = try memoryHeld(ofALogOf: 101)
  #expect(long - short < 10_000_000, "\(short) bytes, then \(long)")
}
