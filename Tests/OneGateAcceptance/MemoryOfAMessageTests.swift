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

/// What a reviewer writes in found/ is bounded by nothing but the disk. A point's file is read up to its bound and no
/// further: of two files past it, the one of 256 MB more costs less than a twentieth of that.
@Test func theMemoryOfAPointsFileDoesNotFollowWhatItsReviewerWrote() throws {
  func held(ofAFileOf bytes: UInt64) throws -> Int {
    try inFolder { folder in
      try write(["1.md": "# One\n"], in: folder)
      // a sparse one, which takes no room on the disk
      let file = try FileHandle(forWritingTo: URL(fileURLWithPath: "\(folder)/1.md"))
      try file.truncate(atOffset: bytes)
      try file.close()
      let text = try answer([try besideTheTests("interrupted-gate"), "found-by-a-reviewer", folder])
      try #require(
        text.contains(" past the 1048576 "), "\(text)")
      let held = try #require(text.components(separatedBy: "held at most ").last)
      return try #require(Int(held), "\(text)")
    }
  }
  let (short, long) = (try held(ofAFileOf: 2 << 20), try held(ofAFileOf: 258 << 20))
  #expect(long - short < 12_000_000, "\(short) bytes, then \(long)")
}

/// Two sparse files take no room on the disk, and the sum of their sizes is past the largest Int, which ends a program. The
/// folder of their point is left out as any other past its bound is.
@Test func twoProofsWhoseSizesHaveNoSumEndNoProgram() throws {
  // of the file systems of a Linux machine the one in memory takes a file so large
  #if os(Linux)
    let holding = "/dev/shm"
  #else
    let holding = FileManager.default.temporaryDirectory.path
  #endif
  let found = "\(holding)/found-\(UUID().uuidString)"
  try write(["1.md": "# One\n", "1/a": "", "1/b": ""], in: found)
  defer { try? FileManager.default.removeItem(atPath: found) }
  for name in ["a", "b"] {
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: "\(found)/1/\(name)"))
    try file.truncate(atOffset: 5_000_000_000_000_000_000)
    try file.close()
  }
  let (end, text) = try attempt([
    try besideTheTests("interrupted-gate"), "found-by-a-reviewer", found,
  ])
  #expect(end == .exited(0), "\(text.asOneLog)")
  #expect(
    text.asOneLog.hasPrefix("found/1/, which holds more than the 1048576 bytes "),
    "\(text.asOneLog)")
}

/// Nor does anything bound how many files a reviewer makes, in found/ or beside a point: of two folders the one of 100,000
/// names more, each of 200 bytes, costs less than half of what its names are.
@Test(arguments: ["", "1/", "1/deep/"])
func theMemoryOfAnAnswerDoesNotFollowHowManyFilesItsReviewerMade(in place: String) throws {
  func held(files count: Int) throws -> Int {
    try inFolder { folder in
      try write(["1.md": "# One\n", "\(place)first": ""], in: folder)
      let long = String(repeating: "n", count: 190)
      for number in 0..<count {
        let file = unsafe open(
          "\(folder)/\(place)\(long)\(1_000_000 + number)", O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Refused("no file \(number) could be made: \(errno)") }
        close(file)
      }
      let text = try answer([try besideTheTests("interrupted-gate"), "found-by-a-reviewer", folder])
      try #require(
        text.contains(" more than the 1000 files and folders "), "\(text.prefix(2000))")
      let held = try #require(text.components(separatedBy: "held at most ").last)
      return try #require(Int(held), "\(text.prefix(2000))")
    }
  }
  let (few, many) = (try held(files: 2_000), try held(files: 102_000))
  #expect(many - few < 10_000_000, "\(few) bytes, then \(many)")
}
