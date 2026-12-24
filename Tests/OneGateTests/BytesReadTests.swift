import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What `reading` makes of the lines that a git of the shell's lines `script` prints, each given to `isRead` first.
private func lines(
  of script: String, stoppingAfter seconds: Int = 600, isRead: (String) throws -> Void = { _ in }
) throws -> [String] {
  try inFolder { folder in
    let git = "\(folder)/git"
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: URL(fileURLWithPath: git))
    try makeExecutable(git)
    return try reading(whatIsPrintedBy: [git], in: folder, stoppingAfter: seconds) { bytes in
      var lines: [String] = []
      while let line = try bytes.part(endedBy: UInt8(ascii: "\n")) {
        lines.append(String(decoding: line, as: UTF8.self))
        try isRead(lines.last ?? "")
      }
      return lines
    }
  }
}

/// As the git of a partial clone does whose origin takes the connection and then says nothing.
@Test(arguments: ["", "echo a line; "])
func aProgramThatSaysNothingMoreIsStoppedAtItsBoundWhileItsOutputIsRead(first: String) throws {
  let refused = try #require(throws: Refused.self) {
    try lines(of: "\(first)exec sleep 900", stoppingAfter: 1)
  }
  #expect(refused.end == .stopped(after: 1), "\(refused)")
}

/// A line that its reader cannot read may be half of one, as the program was ended within it: what ended it is told then, and
/// the reader's own words only of a program that ended well. The bytes past the line are more than a pipe holds.
@Test(
  arguments: [
    ("printf 'half a li'; kill -9 $$", .signaled(SIGKILL)),
    ("echo a line; head -c 1000000 /dev/zero; exit 3", .exited(3)),
    ("echo a line; head -c 1000000 /dev/zero", nil),
  ] as [(String, End?)])
func theEndOfAProgramIsToldInPlaceOfWhatItsReaderSays(script: String, end: End?) throws {
  let refused = try #require(throws: Refused.self) {
    try lines(of: script) { line in throw Refused("not to be read: \(line)") }
  }
  #expect(refused.end == end, "\(refused)")
  #expect(refused.description.hasPrefix("not to be read: ") == (end == nil), "\(refused)")
}
